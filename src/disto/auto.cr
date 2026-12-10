require "./client"
require "./protocol"
require "./transport"

module Disto
  # Auto-discovering, self-healing DISTO connection.
  #
  # Go-style concurrency: a supervisor fiber owns discovery/connection, an
  # event fiber consumes notifications, and a command fiber serializes writes.
  # Consumers read from the channels:
  #
  # ```
  # auto = Disto::Auto.new(Disto::Transport::BlueZ.new)
  # auto.start
  # spawn { loop { puts auto.measurements.receive.distance } }
  # auto.trigger # raiseEvent 10
  # ```
  class Auto
    enum State
      Searching
      Connecting
      Connected
      Disconnected

      def to_s(io : IO) : Nil
        case self
        when Searching    then io << "searching"
        when Connecting   then io << "connecting"
        when Connected    then io << "connected"
        when Disconnected then io << "disconnected"
        end
      end
    end

    getter measurements = Channel(Protocol::BasicMeasurement).new(128)
    getter events = Channel(Protocol::Event).new(256)
    getter states = Channel(State).new(32)
    getter errors = Channel(String).new(32)

    @commands = Channel(String).new(16)
    @client : Client?
    @running = false
    @mutex = Mutex.new
    @last_measurement : Tuple(UInt16, Float32, Float32, Float32)?
    @last_measurement_at = Time.instant
    @address_hint : String?

    def initialize(@transport : Transport, @name_prefix : String = "DISTO", address_hint : String? = nil)
      @address_hint = address_hint || load_address
    end

    def start : self
      return self if @running
      @running = true
      spawn supervisor
      spawn command_worker
      self
    end

    def stop : Nil
      @running = false
      @commands.close
      client = @mutex.synchronize { @client }
      client.try &.release
      @transport.close
    rescue
    end

    # Queue a host-side measurement trigger. The supervisor enters base/app
    # mode first, so callers only need the trigger event.
    def trigger(command : String = Protocol::Command::TRIGGER) : Bool
      return false unless @mutex.synchronize { !@client.nil? }
      select
      when @commands.send(command)
        true
      else
        emit_error("command queue full")
        false
      end
    rescue Channel::ClosedError
      false
    end

    private def supervisor
      while @running
        emit_state(State::Searching)
        device = find_device
        unless device
          sleep 1.second
          next
        end

        emit_state(State::Connecting)
        client : Client? = nil
        begin
          unless @transport.bonded?(device.address)
            @transport.pair(device.address)
          end

          client = Client.new(@transport)
          client.connect(device.address, 20.seconds)
          client.startup
          @address_hint = device.address
          save_address(device.address)
          @mutex.synchronize { @client = client }
          emit_state(State::Connected)
          run_events
        rescue e : Exception
          emit_error(e.message || e.class.name)
        ensure
          @mutex.synchronize { @client = nil }
          begin
            client.try &.disconnect
          rescue
          end
          emit_state(State::Disconnected)
          sleep 2.seconds if @running
        end
      end
    end

    # Prefer the last successfully used address when it is currently in the
    # scan results, otherwise pick the strongest DISTO.
    private def find_device : Device?
      devices = @transport.scan(10.seconds, @name_prefix)
      return nil if devices.empty?
      if hint = @address_hint
        if match = devices.find { |device| device.address == hint }
          return match
        end
      end
      # RSSI is negative dBm: the largest value is the closest device.
      devices.max_by? { |device| device.rssi || Int16::MIN }
    end

    private def load_address : String?
      File.read(address_path).strip
    rescue
      nil
    end

    private def save_address(address : String) : Nil
      path = address_path
      Dir.mkdir_p(File.dirname(path))
      File.write(path, address)
    rescue
    end

    private def address_path : String
      base = ENV["XDG_CONFIG_HOME"]? || File.join(ENV["HOME"]? || ".", ".config")
      File.join(base, "disto", "address")
    end

    # Event fiber: decode notifications and publish them. Exits on link loss.
    private def run_events
      last_check = Time.instant
      loop do
        break unless @running

        if notification = @transport.receive(200.milliseconds)
          if event = Protocol.decode(notification.characteristic, notification.value)
            emit(@events, event)
            value = event.value
            publish_measurement(value) if value.is_a?(Protocol::BasicMeasurement)
          end
        end

        # The device may drop silently; poll the link state periodically.
        if Time.instant - last_check > 3.seconds
          raise "link lost" unless @transport.connected?
          last_check = Time.instant
        end
      end
    end

    private def command_worker
      while @running
        command = @commands.receive?
        break unless command

        client = @mutex.synchronize { @client }
        unless client
          emit_error("not connected")
          next
        end

        begin
          # Base/app mode was entered by `startup` on connect; sending
          # raiseEvent 300 here as well produces a duplicate measurement.
          client.send_command(command)
        rescue e
          emit_error(e.message || "command failed")
        end
      end
    end

    # The device can emit the same packet for both the base-mode entry and the
    # trigger. Suppress identical packets inside a short window.
    private def publish_measurement(measurement : Protocol::BasicMeasurement) : Nil
      key = {measurement.counter, measurement.distance, measurement.inclination, measurement.direction}
      now = Time.instant
      return if key == @last_measurement && now - @last_measurement_at < 600.milliseconds
      @last_measurement = key
      @last_measurement_at = now
      emit(@measurements, measurement)
    end

    private def emit_state(state : State) : Nil
      emit(@states, state)
    end

    private def emit_error(message : String) : Nil
      emit(@errors, message)
    end

    # Non-blocking channel send: drop rather than stall the supervisor when
    # the consumer is slow.
    private def emit(channel : Channel(T), value : T) : Nil forall T
      select
      when channel.send(value)
      else
      end
    end
  end
end
