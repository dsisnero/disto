require "./protocol"
require "./format"
require "./profile"
require "./reading"
require "./transport"

module Disto
  # Raised when a device cannot do something the API exposes, e.g. remote laser
  # control on an X-series DISTO.
  class Unsupported < Exception
  end

  # The public, device-neutral API: one object per connected DISTO.
  #
  # `Session` hides every difference that the hardware and the platforms
  # otherwise leak:
  #
  # * **transport** - BlueZ or CoreBluetooth (btleplug) is chosen per platform;
  # * **identifier** - a Bluetooth MAC on Linux, a CoreBluetooth UUID on macOS;
  #   both are opaque strings, and omitting the identifier auto-discovers;
  # * **dialect** - D-series single-letter commands vs X-series `raiseEvent`
  #   text, resolved by `Profile` from the reported model name;
  # * **packet layout** - 4-byte scalar distance vs the 20-byte X-series packet,
  #   both normalized to `Reading`;
  # * **bonding** - OS-owned on macOS/Windows, BlueZ-owned on Linux.
  #
  # ```
  # Disto.open.tap do |disto|
  #   puts disto.model   # => "X4-1"
  #   puts disto.measure # => 0.694 m · tilt -0.51°
  #   disto.close
  # end
  # ```
  class Session
    getter transport : Transport
    getter id : String
    getter device : Device?
    getter profile : Profile
    getter subscribed = [] of String
    getter subscribe_failures = [] of String
    getter manufacturer : String?
    getter battery : UInt8?

    @model : String?

    # Connect to `id`, or discover a DISTO when it is omitted.
    #
    # `family` overrides dialect detection, which is the escape hatch for units
    # whose `MODEL_NAME` characteristic is unreadable (some D1/D110 firmware).
    # `scan_timeout` bounds discovery; `timeout` bounds connect/gatt setup.
    def self.open(id : String? = nil, transport : Transport? = nil,
                  family : Profile::Family? = nil,
                  timeout : Time::Span = 30.seconds,
                  scan_timeout : Time::Span = 10.seconds,
                  name_prefix : String = "DISTO") : Session
      io = transport || Transport.default
      device = id ? nil : find(io, scan_timeout, name_prefix)
      address = id || device.try(&.address)
      unless address
        io.close
        raise Transport::Error.new(
          "no DISTO found: wake it (display and Bluetooth icon on), make sure " \
          "the phone app is disconnected, and try again"
        )
      end

      begin
        io.connect(address, timeout)
        session = new(io, address, device, family)
        session.start
        session
      rescue e
        io.close
        raise e
      end
    end

    # Discover the strongest DISTO, or `nil`.
    def self.find(transport : Transport, timeout : Time::Span = 20.seconds,
                  name_prefix : String = "DISTO") : Device?
      transport.find(timeout, name_prefix)
    end

    # Connect, yield the session, then always release the device.
    #
    # ```
    # Disto.open do |disto|
    #   puts disto.measure.format
    # end # disconnected and released even if the block raises
    # ```
    def self.open(id : String? = nil, transport : Transport? = nil,
                  family : Profile::Family? = nil,
                  timeout : Time::Span = 30.seconds,
                  scan_timeout : Time::Span = 10.seconds,
                  name_prefix : String = "DISTO",
                  & : Session ->) : Nil
      session = open(id, transport, family, timeout, scan_timeout, name_prefix)
      begin
        yield session
      ensure
        session.release
      end
    end

    def initialize(@transport : Transport, @id : String, @device : Device?,
                   @family : Profile::Family? = nil)
      @profile = Profile.for_model(nil)
    end

    # Identify the device, subscribe and run the startup sequence. Called by
    # `Session.open`; `profile` is valid once it returns.
    def start : Nil
      @model = read_text(Protocol::MODEL_NAME)
      family = @family
      @profile = family ? Profile.new(@model, family) : Profile.for_model(@model)

      @subscribed.clear
      @subscribe_failures.clear
      @profile.measurement_characteristics.each do |characteristic|
        @transport.subscribe(characteristic.uuid)
        @subscribed << characteristic.uuid
      rescue
        # Not every characteristic supports notifications on every model.
        @subscribe_failures << characteristic.uuid
      end

      @manufacturer = read_text(Protocol::MANUFACTURER_NAME)
      @battery = read_battery

      startup = @profile.startup_commands
      startup.each { |command| send?(command) }
      # The firmware ignores a trigger that arrives while it is still entering
      # app/base mode: `raiseEvent 10` sent immediately after `raiseEvent 300`
      # is silently dropped (observed on X-series firmware 1.2.1.49).
      sleep 400.milliseconds unless startup.empty?
    end

    # --- identity ---------------------------------------------------------

    def model : String?
      @model
    end

    # A printable name: the model, or "DISTO" when the model is unreadable.
    def display_model : String
      @model || "DISTO"
    end

    # --- capabilities -----------------------------------------------------

    def laser? : Bool
      @profile.laser?
    end

    def tilt? : Bool
      @profile.tilt?
    end

    def direction? : Bool
      @profile.direction?
    end

    # --- measurements -----------------------------------------------------

    # Trigger a measurement and return it, or `nil` on timeout.
    #
    # The transport differences are handled by `Profile`: legacy devices get
    # `g`, X-series devices get `raiseEvent 10`. A trigger that arrives while
    # the instrument is asleep (or still entering app mode) is silently
    # dropped, so an attempt that produces nothing is re-armed and retried.
    def measure?(timeout : Time::Span = 15.seconds) : Reading?
      deadline = Time.instant + timeout
      attempt = 0

      loop do
        attempt += 1
        rearm if attempt > 1
        send?(@profile.measure_command)

        window = 4.seconds
        remaining = deadline - Time.instant
        window = remaining if remaining < window
        break if window <= Time::Span.zero
        if reading = reading(window)
          return reading
        end
        break if Time.instant >= deadline || attempt >= 3
      end

      nil
    end

    # Trigger a measurement and return it, raising on timeout.
    def measure(timeout : Time::Span = 15.seconds) : Reading
      measure?(timeout) || raise Transport::Error.new(
        "no measurement from #{display_model} within #{timeout}"
      )
    end

    # Wait for the next measurement the device pushes (button press, autosend,
    # or a host trigger on another central).
    def reading(timeout : Time::Span = 10.seconds) : Reading?
      deadline = Time.instant + timeout
      loop do
        remaining = deadline - Time.instant
        return nil if remaining <= Time::Span.zero
        note = @transport.receive(remaining)
        next unless note
        event = Protocol.decode(note.characteristic, note.value)
        next unless event
        if reading = Reading.from_event(event)
          return reading
        end
      end
    end

    # Read the measurement the device currently holds, without triggering.
    def read_reading : Reading?
      characteristic =
        if @profile.legacy?
          Protocol::Characteristic::Distance
        else
          Protocol::Characteristic::BasicMeasurementValues
        end
      data = @transport.read(characteristic.uuid)
      data.try { |bytes| Reading.from_bytes(characteristic, bytes) }
    end

    # Yield readings until `idle` elapses without one.
    def stream(idle : Time::Span = 1.second, & : Reading ->) : Nil
      loop do
        reading = reading(idle)
        break unless reading
        yield reading
      end
    end

    # --- control ----------------------------------------------------------

    # Switch the measuring laser on or off. Raises `Unsupported` when the
    # device/dialect has no remote laser control.
    def laser(on : Bool) : Nil
      command = on ? @profile.laser_on_command : @profile.laser_off_command
      unless command
        raise Unsupported.new(
          "#{display_model} has no remote laser control over BLE " \
          "(only the D-series dialect documents 'o'/'p')"
        )
      end
      send(command)
    end

    # Send a raw command in this device's dialect.
    def send(command : String) : Nil
      data = @profile.frame(command)
      failures = [] of String
      @profile.command_characteristics.each do |characteristic|
        @transport.write(characteristic.uuid, data)
        return
      rescue e
        failures << "#{characteristic.uuid}: #{e.message}"
      end
      raise Transport::Error.new("could not send #{command.inspect}: #{failures.join("; ")}")
    end

    # Best-effort `send`: models without a usable command channel still stream.
    def send?(command : String) : Bool
      send(command)
      true
    rescue
      false
    end

    def close : Nil
      @transport.close
    end

    # Disconnect and ask the platform to stop reconnecting, so the DISTO is
    # free for another central. Linux/BlueZ also clears the trusted flag;
    # on macOS/Windows the OS owns the bond, so only our GATT link is dropped
    # (a system HID/keyboard bond stays until the user forgets the device).
    #
    # Safe to call more than once.
    def release : Nil
      @transport.release(@id)
    rescue
      # Releasing an already-closed link is not an error.
    end

    def disconnect : Nil
      @transport.disconnect
    end

    # Put an unresponsive instrument back into app mode and re-enable reporting.
    private def rearm : Nil
      commands = [@profile.app_mode_command, @profile.enable_reporting_command].compact
      return if commands.empty?
      commands.each { |command| send?(command) }
      sleep 300.milliseconds
    end

    private def read_text(uuid : String) : String?
      data = @transport.read(uuid)
      return nil unless data
      text = String.new(data).scrub.gsub("\u0000", "").strip
      text.empty? ? nil : text
    rescue
      nil
    end

    private def read_battery : UInt8?
      data = @transport.read(Protocol::BATTERY_LEVEL)
      data.try { |bytes| bytes.empty? ? nil : bytes[0] }
    rescue
      nil
    end
  end
end
