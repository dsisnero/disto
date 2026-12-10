require "./protocol"
require "./transport"

module Disto
  # High-level DISTO client: subscribes to the measurement characteristics and
  # turns transport notifications into typed `Protocol::Event`s.
  class Client
    # Characteristics worth subscribing to. Command/transmit channels are
    # write-only and PnP ID is read-only, so they are skipped.
    WATCH_CHARACTERISTICS = [
      Protocol::Characteristic::BasicMeasurementValues,
      Protocol::Characteristic::Distance,
      Protocol::Characteristic::Inclination,
      Protocol::Characteristic::GeographicDirection,
      Protocol::Characteristic::HorizontalIncline,
      Protocol::Characteristic::VerticalIncline,
      Protocol::Characteristic::StateResponse,
      Protocol::Characteristic::ImuQuaternion,
      Protocol::Characteristic::ImuAccAndRot,
      Protocol::Characteristic::Magnetometer,
      Protocol::Characteristic::P2pMeasurements,
      Protocol::Characteristic::ComEvent,
      Protocol::Characteristic::ComTransmit,
      Protocol::Characteristic::ComReceive,
      Protocol::Characteristic::BatteryLevel,
    ]

    getter transport : Transport
    getter address : String?
    getter subscribed = [] of String
    getter subscribe_failures = [] of String

    # One result from `probe_events`.
    record EventProbe, event : Int32, response : String?, measurement : Protocol::BasicMeasurement?

    def initialize(@transport : Transport)
    end

    def scan(duration : Time::Span = 5.seconds, name_prefix : String = "DISTO") : Array(Device)
      @transport.scan(duration, name_prefix)
    end

    # Connect, subscribe to everything useful, then run the official app's
    # startup sequence.
    def connect(address : String, timeout : Time::Span = 30.seconds) : Nil
      @transport.connect(address, timeout)
      @address = address
      @transport.trust(address)
      subscribe_all
    end

    # Disconnect and release the device so the OS does not reconnect. On BlueZ
    # this clears the trusted flag; the cached address is forgotten either way.
    def release : Nil
      address = @address
      @address = nil
      if address
        @transport.release(address)
      else
        @transport.disconnect
      end
    end

    def disconnect : Nil
      @transport.disconnect
    end

    def connected? : Bool
      @transport.connected?
    end

    def subscribe_all : Nil
      @subscribed.clear
      @subscribe_failures.clear
      WATCH_CHARACTERISTICS.each do |characteristic|
        begin
          @transport.subscribe(characteristic.uuid)
          @subscribed << characteristic.uuid
        rescue
          # Not every characteristic supports notifications on every model.
          @subscribe_failures << characteristic.uuid
        end
      end
    end

    # What the official app sends right after subscribing. Best effort: some
    # models (including the X4 we tested) expose no command channel.
    def startup : Nil
      send_command(Protocol::Command::GET_SOFTWARE_VERSION_APP)
      send_command(Protocol::Command::ENABLE_REPORTING)
      send_command(Protocol::Command::START_BASE_MODE)
    rescue
      # No command characteristic; measurements are still pushed.
    end

    # Write a plain-text command to the command channel. Falls back to the
    # serial-over-BLE receive channel on models without `COMMAND`.
    def send_command(command : String) : Nil
      data = Protocol::Command.frame(command)
      begin
        @transport.write(Protocol::COMMAND, data)
      rescue
        @transport.write(Protocol::COM_RECEIVE, data)
      end
    end

    # Trigger a measurement from the host and wait for the result.
    #
    # X4-1 firmware (1.2.1.49) accepts `raiseEvent 10` (DistanceDC) and
    # `raiseEvent 100` (StartMeasurePlan); `raiseEvent 300` puts it in app/base
    # mode first. The older serial single letters are rejected.
    def trigger(command : String = Protocol::Command::TRIGGER,
                timeout : Time::Span = 15.seconds) : Protocol::BasicMeasurement?
      startup
      sleep 0.4.seconds
      send_command(command)
      measurement(timeout)
    end

    # Backwards-compatible single shot.
    def measure(timeout : Time::Span = 15.seconds) : Protocol::BasicMeasurement?
      trigger(Protocol::Command::TRIGGER, timeout)
    end

    # Read and decode one characteristic.
    def read_event(uuid : String) : Protocol::Event?
      data = @transport.read(uuid)
      data && Protocol.decode(uuid, data)
    end

    def model_name : String?
      read_event(Protocol::MODEL_NAME).try do |event|
        event.value.as?(String)
      end
    end

    def manufacturer : String?
      read_event(Protocol::MANUFACTURER_NAME).try do |event|
        event.value.as?(String)
      end
    end

    def battery_level : UInt8?
      read_event(Protocol::BATTERY_LEVEL).try do |event|
        event.value.as?(UInt8)
      end
    end

    # Next decoded event, or nil on timeout.
    def next_event(timeout : Time::Span = 1.second) : Protocol::Event?
      notification = @transport.receive(timeout)
      notification && Protocol.decode(notification.characteristic, notification.value)
    end

    # Send `raiseEvent N` for each event and report what the firmware does.
    # Responses arrive as text on 0121/0122; measurements on 010d.
    def probe_events(events : Enumerable(Int32), settle : Time::Span = 400.milliseconds,
                     before_send : Proc(Int32, Nil)? = nil,
                     & : EventProbe ->) : Nil
      events.each do |event_number|
        begin
          before_send.try &.call(event_number)
          send_command(Protocol::Command.raise_event(event_number))
          response : String? = nil
          measurement : Protocol::BasicMeasurement? = nil
          deadline = Time.instant + settle

          while Time.instant < deadline
            event = next_event(50.milliseconds)
            next unless event
            value = event.value
            case value
            when String
              if event.characteristic.com_transmit? || event.characteristic.com_event?
                response = value
              end
            when Protocol::BasicMeasurement
              measurement = value
            end
          end

          yield EventProbe.new(event_number, response, measurement)
        rescue e : Exception
          # Some events (e.g. 13) make the firmware drop/abort the link.
          yield EventProbe.new(event_number, "error: #{e.message}", nil)
          break
        end
      end
    end

    # Block until a full basic measurement arrives, or nil on timeout.
    def measurement(timeout : Time::Span = 10.seconds) : Protocol::BasicMeasurement?
      deadline = Time.instant + timeout
      loop do
        remaining = deadline - Time.instant
        break if remaining <= Time::Span.zero
        event = next_event(remaining)
        next unless event
        value = event.value
        return value if value.is_a?(Protocol::BasicMeasurement)
      end
      nil
    end
  end
end
