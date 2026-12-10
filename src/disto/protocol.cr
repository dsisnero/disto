# Leica DISTO BLE protocol.
#
# Everything in this module is pure: UUIDs, packet layouts and decoding. It has
# no Bluetooth dependency, so all of it is unit-testable against captured bytes.
# The BLE transport is a separate concern (see `Disto::Transport`).
module Disto::Protocol
  # All DISTO characteristics share the base
  # `3ab1XXXX-f831-4395-b29d-570977d5bf94`.
  SERVICE = "3ab10100-f831-4395-b29d-570977d5bf94"

  # Distance. Notify. `f32` little-endian, metres.
  DISTANCE = "3ab10101-f831-4395-b29d-570977d5bf94"
  # Unit the device displays distance in. Notify. `u16`.
  DISTANCE_DISPLAY_UNIT = "3ab10102-f831-4395-b29d-570977d5bf94"
  # Inclination. Notify. `f32` little-endian, radians.
  INCLINATION = "3ab10103-f831-4395-b29d-570977d5bf94"
  # Unit the device displays inclination in. Notify. `u16`.
  INCLINATION_DISPLAY_UNIT = "3ab10104-f831-4395-b29d-570977d5bf94"
  # Geographic (compass) direction. Notify. `f32`.
  GEOGRAPHIC_DIRECTION = "3ab10105-f831-4395-b29d-570977d5bf94"
  # Unit for geographic direction. Notify. `u16`.
  GEOGRAPHIC_DIRECTION_DISPLAY_UNIT = "3ab10106-f831-4395-b29d-570977d5bf94"
  # Horizontal incline. Notify. `f32`.
  HORIZONTAL_INCLINE = "3ab10107-f831-4395-b29d-570977d5bf94"
  # Vertical incline. Notify. `f32`.
  VERTICAL_INCLINE = "3ab10108-f831-4395-b29d-570977d5bf94"
  # Command channel. Host writes a UTF-8 command string here.
  COMMAND = "3ab10109-f831-4395-b29d-570977d5bf94"
  # Device state / command response. Notify.
  STATE_RESPONSE = "3ab1010a-f831-4395-b29d-570977d5bf94"
  # Device model name. Read.
  MODEL_NAME = "3ab1010c-f831-4395-b29d-570977d5bf94"
  # All measurement values in one 20-byte packet. Notify.
  BASIC_MEASUREMENT_VALUES = "3ab1010d-f831-4395-b29d-570977d5bf94"
  # Point-to-point measurement, 12 bytes. Field layout unknown. Notify.
  P2P_MEASUREMENTS = "3ab1010f-f831-4395-b29d-570977d5bf94"
  # IMU orientation quaternion, 18 bytes. Notify.
  IMU_QUATERNION = "3ab10110-f831-4395-b29d-570977d5bf94"
  # IMU acceleration and rotation, 18 bytes. Notify.
  IMU_ACC_AND_ROT = "3ab10111-f831-4395-b29d-570977d5bf94"
  # Magnetometer, 14 bytes. Notify.
  MAGNETOMETER = "3ab10112-f831-4395-b29d-570977d5bf94"
  # Serial-over-BLE receive channel. Notify.
  COM_RECEIVE = "3ab10120-f831-4395-b29d-570977d5bf94"
  # Serial-over-BLE transmit channel. Write.
  COM_TRANSMIT = "3ab10121-f831-4395-b29d-570977d5bf94"
  # Serial-over-BLE event channel. Notify.
  COM_EVENT = "3ab10122-f831-4395-b29d-570977d5bf94"

  # Standard Bluetooth SIG Battery Service level, percent. Notify.
  BATTERY_LEVEL = "00002a19-0000-1000-8000-00805f9b34fb"
  # Standard Device Information manufacturer name. Read.
  MANUFACTURER_NAME = "00002a29-0000-1000-8000-00805f9b34fb"
  # Standard Device Information PnP ID. Read.
  PNP_ID = "00002a50-0000-1000-8000-00805f9b34fb"

  # Every characteristic the DISTO protocol names.
  enum Characteristic
    Distance
    DistanceDisplayUnit
    Inclination
    InclinationDisplayUnit
    GeographicDirection
    GeographicDirectionDisplayUnit
    HorizontalIncline
    VerticalIncline
    Command
    StateResponse
    ModelName
    BasicMeasurementValues
    P2pMeasurements
    ImuQuaternion
    ImuAccAndRot
    Magnetometer
    ComReceive
    ComTransmit
    ComEvent
    BatteryLevel
    ManufacturerName
    PnpId

    # The GATT UUID of this characteristic.
    def uuid : String
      case self
      when Distance                       then DISTANCE
      when DistanceDisplayUnit            then DISTANCE_DISPLAY_UNIT
      when Inclination                    then INCLINATION
      when InclinationDisplayUnit         then INCLINATION_DISPLAY_UNIT
      when GeographicDirection            then GEOGRAPHIC_DIRECTION
      when GeographicDirectionDisplayUnit then GEOGRAPHIC_DIRECTION_DISPLAY_UNIT
      when HorizontalIncline              then HORIZONTAL_INCLINE
      when VerticalIncline                then VERTICAL_INCLINE
      when Command                        then COMMAND
      when StateResponse                  then STATE_RESPONSE
      when ModelName                      then MODEL_NAME
      when BasicMeasurementValues         then BASIC_MEASUREMENT_VALUES
      when P2pMeasurements                then P2P_MEASUREMENTS
      when ImuQuaternion                  then IMU_QUATERNION
      when ImuAccAndRot                   then IMU_ACC_AND_ROT
      when Magnetometer                   then MAGNETOMETER
      when ComReceive                     then COM_RECEIVE
      when ComTransmit                    then COM_TRANSMIT
      when ComEvent                       then COM_EVENT
      when BatteryLevel                   then BATTERY_LEVEL
      when ManufacturerName               then MANUFACTURER_NAME
      when PnpId                          then PNP_ID
      else                                     raise "unreachable"
      end
    end

    # Look a UUID up; `nil` for anything the protocol does not name.
    def self.from_uuid?(uuid : String) : Characteristic?
      case uuid.downcase
      when DISTANCE                          then Distance
      when DISTANCE_DISPLAY_UNIT             then DistanceDisplayUnit
      when INCLINATION                       then Inclination
      when INCLINATION_DISPLAY_UNIT          then InclinationDisplayUnit
      when GEOGRAPHIC_DIRECTION              then GeographicDirection
      when GEOGRAPHIC_DIRECTION_DISPLAY_UNIT then GeographicDirectionDisplayUnit
      when HORIZONTAL_INCLINE                then HorizontalIncline
      when VERTICAL_INCLINE                  then VerticalIncline
      when COMMAND                           then Command
      when STATE_RESPONSE                    then StateResponse
      when MODEL_NAME                        then ModelName
      when BASIC_MEASUREMENT_VALUES          then BasicMeasurementValues
      when P2P_MEASUREMENTS                  then P2pMeasurements
      when IMU_QUATERNION                    then ImuQuaternion
      when IMU_ACC_AND_ROT                   then ImuAccAndRot
      when MAGNETOMETER                      then Magnetometer
      when COM_RECEIVE                       then ComReceive
      when COM_TRANSMIT                      then ComTransmit
      when COM_EVENT                         then ComEvent
      when BATTERY_LEVEL                     then BatteryLevel
      when MANUFACTURER_NAME                 then ManufacturerName
      when PNP_ID                            then PnpId
      end
    end
  end

  # A display-unit code as the device sends it.
  #
  # Only two values have been observed, both on a D2G: `9` while measuring in
  # metres and `24` while reporting inclination in radians. The full enum is
  # unknown, so unknown codes pass through intact.
  struct UnitCode
    getter value : UInt16

    def initialize(@value : UInt16)
    end

    # Observed on a D2G measuring in metres.
    METRES = UnitCode.new(9_u16)
    # Observed on a D2G, which reports inclination in radians.
    RADIANS = UnitCode.new(24_u16)

    # Decode the little-endian 16-bit value the `*_DISPLAY_UNIT`
    # characteristics carry.
    def self.parse(bytes : Bytes) : UnitCode?
      v = Disto::Protocol.as_u16?(bytes)
      v && new(v)
    end

    def to_s(io : IO) : Nil
      case self
      when METRES  then io << "metres"
      when RADIANS then io << "radians"
      else              io << "unit " << @value
      end
    end
  end

  # The 20-byte `BASIC_MEASUREMENT_VALUES` packet.
  #
  # Three little-endian floats, then three unit codes, then a status word.
  struct BasicMeasurement
    # Wire size of the packet.
    LEN = 20

    # Metres.
    getter distance : Float32
    # **Radians.** Zero unless the tilt display is enabled on the device.
    # Use `inclination_deg` for degrees.
    getter inclination : Float32
    # Compass direction, presumed radians by symmetry with `inclination`.
    getter direction : Float32
    getter distance_unit : UnitCode
    getter inclination_unit : UnitCode
    getter direction_unit : UnitCode
    getter timestamp_and_flags : UInt16

    def initialize(@distance, @inclination, @direction,
                   @distance_unit, @inclination_unit, @direction_unit,
                   @timestamp_and_flags)
    end

    # Decode a packet. `nil` if it is shorter than `LEN`.
    def self.parse(bytes : Bytes) : BasicMeasurement?
      return nil if bytes.size < LEN
      new(
        Disto::Protocol.f32_at(bytes, 0),
        Disto::Protocol.f32_at(bytes, 4),
        Disto::Protocol.f32_at(bytes, 8),
        UnitCode.new(Disto::Protocol.u16_at(bytes, 12)),
        UnitCode.new(Disto::Protocol.u16_at(bytes, 14)),
        UnitCode.new(Disto::Protocol.u16_at(bytes, 16)),
        Disto::Protocol.u16_at(bytes, 18),
      )
    end

    # Inclination in degrees. The wire value is radians.
    def inclination_deg : Float32
      @inclination * (180.0_f32 / Math::PI.to_f32)
    end

    # Low bits of `timestamp_and_flags`, a per-measurement sequence counter.
    def counter : UInt16
      @timestamp_and_flags & 0x3fff_u16
    end

    # High bits of `timestamp_and_flags`. Always `0b11` on a D2G.
    def flag_bits : UInt16
      @timestamp_and_flags >> 14
    end
  end

  # The 18-byte `IMU_QUATERNION` packet.
  struct Quaternion
    LEN = 18

    getter x : Float32
    getter y : Float32
    getter z : Float32
    getter w : Float32
    getter timestamp_and_flags : UInt16

    def initialize(@x, @y, @z, @w, @timestamp_and_flags)
    end

    def self.parse(bytes : Bytes) : Quaternion?
      return nil if bytes.size < LEN
      new(
        Disto::Protocol.f32_at(bytes, 0),
        Disto::Protocol.f32_at(bytes, 4),
        Disto::Protocol.f32_at(bytes, 8),
        Disto::Protocol.f32_at(bytes, 12),
        Disto::Protocol.u16_at(bytes, 16),
      )
    end
  end

  # The 14-byte `MAGNETOMETER` packet.
  struct Magnetometer
    LEN = 14

    getter x : Float32
    getter y : Float32
    getter z : Float32
    getter timestamp_and_flags : UInt16

    def initialize(@x, @y, @z, @timestamp_and_flags)
    end

    def self.parse(bytes : Bytes) : Magnetometer?
      return nil if bytes.size < LEN
      new(
        Disto::Protocol.f32_at(bytes, 0),
        Disto::Protocol.f32_at(bytes, 4),
        Disto::Protocol.f32_at(bytes, 8),
        Disto::Protocol.u16_at(bytes, 12),
      )
    end
  end

  # Commands written to `COMMAND` as plain UTF-8 text, CRLF-terminated.
  module Command
    # Replies `getDiscoStatus: <0-3>`. The misspelling is the device's.
    GET_DISTO_STATUS = "getDiscoStatus"
    # Replies `getLevelStatus: 0|1`.
    GET_LEVEL_STATUS = "getLevelStatus"
    # Firmware version query.
    GET_SOFTWARE_VERSION = "getSoftwareVersion"
    # The variant the official app sends at startup.
    GET_SOFTWARE_VERSION_APP = "getSoftwareVersion app"

    # What the official app sends, in order, immediately after subscribing.
    INIT_SEQUENCE = ["getSoftwareVersion app", "raiseEvent 300"]

    # Commands to try against a device with an unknown command set.
    PROBE = [
      "getSoftwareVersion app",
      "raiseEvent 300",
      "raiseEvent 10",
      "raiseEvent 11",
      "raiseEvent 12",
      "raiseEvent 100",
      "getDiscoStatus",
      "getLevelStatus",
      "getSoftwareVersion",
      "a", "g", "o", "p", "s", "c", "?",
    ]

    # Verified on DISTO X4-1 firmware 1.2.1.49 (BLE app mode).
    DISTANCE_DC        = "raiseEvent 10" # single distance trigger
    START_MEASURE_PLAN = "raiseEvent 100"
    START_SMART_ROOM   = "raiseEvent 200"
    START_BASE_MODE    = "raiseEvent 300" # app/base mode; send before triggering
    ENABLE_REPORTING   = "raiseEvent 100" # X3/X4 enable measurement stream
    KEEPALIVE          = "raiseEvent 400" # X3 desktop keepalive; X4 rejects it
    TRIGGER            = DISTANCE_DC

    # `eX3DistoEventOrStatus`, recovered from the desktop software. COM_EVENT
    # (3ab10122) pushes these as ASCII numbers. A wire value of 14 has been
    # observed outside this enum; names are best-effort.
    EVENT_NAMES = {
       0 => "BtUnknownEventOrStatus",
       1 => "BtEventOk",
       2 => "BtEventBack",
       3 => "BtEventCancel",
       4 => "BtDiscoConnected",
       5 => "BtDiscoConnectedCalibrated",
       6 => "BtDiscoDisconnected",
       7 => "BtDiscoError",
       8 => "BtDiscoMoveAlert",
       9 => "BtRaiseEventAck",
      10 => "LevelStatusNotLeveled",
      11 => "LevelStatusLeveled",
      12 => "BtSoftwareVersion",
    }

    def self.event_name(code : Int32) : String?
      EVENT_NAMES[code]?
    end

    # `raiseEvent <n>`; known values of n are 10, 11, 12, 100 and 300.
    def self.raise_event(n : Int) : String
      "raiseEvent #{n}"
    end

    # Frame a command for the wire: the text followed by CRLF.
    def self.frame(cmd : String) : Bytes
      (cmd + "\r\n").to_slice
    end
  end

  # The value carried by a decoded `Event`.
  alias EventValue = BasicMeasurement | Quaternion | Magnetometer |
                     UnitCode | Float32 | UInt8 | String | Bytes

  # One decoded notification or characteristic read.
  record Event, characteristic : Characteristic, value : EventValue

  # A measurement field is meaningful only if it is exactly zero or a normal
  # float. Subnormal values would otherwise print as noise.
  def self.plausible?(v : Float32) : Bool
    return true if v == 0.0_f32
    v.finite? && v.abs >= Float32::MIN_POSITIVE
  end

  # Little-endian `f32`, the encoding the scalar measurement characteristics use.
  def self.as_f32?(bytes : Bytes) : Float32?
    return nil if bytes.size < 4
    IO::ByteFormat::LittleEndian.decode(Float32, bytes[0, 4])
  end

  # Little-endian `u16`, the encoding the display-unit characteristics use.
  def self.as_u16?(bytes : Bytes) : UInt16?
    return nil if bytes.size < 2
    IO::ByteFormat::LittleEndian.decode(UInt16, bytes[0, 2])
  end

  # Decode one notification or read value. `nil` if the UUID is unknown or the
  # payload is too short for its characteristic.
  def self.decode(uuid : String, data : Bytes) : Event?
    char = Characteristic.from_uuid?(uuid)
    return nil unless char

    case char
    when .distance?, .inclination?, .geographic_direction?,
         .horizontal_incline?, .vertical_incline?
      v = as_f32?(data)
      v && Event.new(char, v)
    when .distance_display_unit?, .inclination_display_unit?,
         .geographic_direction_display_unit?
      u = UnitCode.parse(data)
      u && Event.new(char, u)
    when .battery_level?
      return nil if data.empty?
      Event.new(char, data[0])
    when .basic_measurement_values?
      BasicMeasurement.parse(data).try { |measurement| Event.new(char, measurement) }
    when .imu_quaternion?
      Quaternion.parse(data).try { |quaternion| Event.new(char, quaternion) }
    when .magnetometer?
      Magnetometer.parse(data).try { |magnetometer| Event.new(char, magnetometer) }
    when .model_name?, .manufacturer_name?, .state_response?,
         .com_event?, .com_receive?, .com_transmit?
      Event.new(char, String.new(data).scrub.gsub("\u0000", "").strip)
    else
      Event.new(char, data)
    end
  end

  def self.f32_at(bytes : Bytes, offset : Int32) : Float32
    IO::ByteFormat::LittleEndian.decode(Float32, bytes[offset, 4])
  end

  def self.u16_at(bytes : Bytes, offset : Int32) : UInt16
    IO::ByteFormat::LittleEndian.decode(UInt16, bytes[offset, 2])
  end
end
