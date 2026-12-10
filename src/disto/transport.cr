require "./protocol"

module Disto
  # A DISTO device found during a scan.
  record Device,
    address : String,
    name : String? = nil,
    rssi : Int16? = nil,
    service_uuids : Array(String) = [] of String

  # One characteristic notification, still in wire form.
  record Notification, characteristic : String, value : Bytes

  # Platform Bluetooth transport.
  #
  # Implementations own the BLE stack and speak in raw UUIDs/bytes; all device
  # semantics live in `Disto::Protocol` and `Disto::Client`.
  abstract class Transport
    # Raised by non-BlueZ transports when a platform operation fails.
    class Error < Exception
    end

    # Discover DISTO devices for `duration`. A device is kept when its name
    # matches `name_prefix` (case-insensitive) or it advertises the DISTO
    # service.
    abstract def scan(duration : Time::Span, name_prefix : String = "DISTO") : Array(Device)

    # Connect to a device address and resolve its GATT characteristics.
    abstract def connect(address : String, timeout : Time::Span = 30.seconds) : Nil

    abstract def disconnect : Nil

    abstract def connected? : Bool

    # Enable notifications for a characteristic UUID.
    abstract def subscribe(uuid : String) : Nil

    # Write bytes to a characteristic UUID.
    abstract def write(uuid : String, data : Bytes) : Nil

    # Read a characteristic UUID, or nil if it has no readable value.
    abstract def read(uuid : String, timeout : Time::Span = 7.5.seconds) : Bytes?

    # Wait for the next notification, or nil on timeout.
    abstract def receive(timeout : Time::Span = 1.second) : Notification?

    # Discover the strongest matching device, or nil on timeout. Used for
    # address-less ("just connect to my DISTO") operation.
    def find(timeout : Time::Span = 20.seconds, name_prefix : String = "DISTO") : Device?
      scan(timeout, name_prefix).min_by? { |device| device.rssi || Int16::MAX }
    end

    # Mark the device trusted so BlueZ may reconnect to it automatically.
    # Best effort; not every platform has this concept.
    def trust(address : String) : Nil
    end

    # Disconnect and stop the platform from immediately reconnecting. On BlueZ
    # this also clears the trusted flag; other platforms just disconnect.
    def release(address : String) : Nil
      disconnect
    end

    # Whether the device is paired/bonded. Platforms without bonding return true.
    def bonded?(address : String) : Bool
      true
    end

    # Perform a one-time bond. Platforms without bonding return true.
    def pair(address : String) : Bool
      true
    end

    # Release the platform connection.
    abstract def close : Nil

    # Optional diagnostic: connect and return the GATT tree.
    def probe(address : String, timeout : Time::Span = 20.seconds) : Array(Tuple(String, Array(String)))
      [] of Tuple(String, Array(String))
    end
  end
end
