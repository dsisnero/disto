require "./protocol"
require "./format"

module Disto
  # One distance reading, normalized across device families.
  #
  # This is the value type of the public API: whatever the device sent (a
  # 20-byte X-series packet or a bare 4-byte D-series float), callers get the
  # same fields. Fields a device cannot report are `nil` rather than zero, so
  # "not supported" is never confused with "measured 0".
  struct Reading
    # Distance in metres. Every DISTO reports distance in metres on the wire;
    # display-unit codes only describe how the device's own screen is set.
    getter distance : Float32

    # Inclination in degrees, if the device reports it.
    getter tilt : Float64?

    # Compass/azimuth direction in degrees, if the device reports it.
    getter direction : Float64?

    # Raw display-unit code from the device. The numbering is family-specific
    # and only partly known (`0` = m on the D-series `0102` characteristic),
    # so it is exposed verbatim instead of being reinterpreted.
    getter unit_code : UInt16?

    # Per-measurement sequence counter from the modern packet, if present.
    getter sequence : UInt16?

    # When the reading was decoded.
    getter at : Time

    def initialize(@distance : Float32, @tilt : Float64? = nil,
                   @direction : Float64? = nil, @unit_code : UInt16? = nil,
                   @sequence : UInt16? = nil, @at : Time = Time.local)
    end

    # Normalize a decoded protocol event, or `nil` if it is not a measurement.
    #
    # * modern: `010d` -> `Protocol::BasicMeasurement` (distance, tilt,
    #   direction, units, counter)
    # * legacy: `0101` -> little-endian `f32` metres
    def self.from_event(event : Protocol::Event) : Reading?
      case value = event.value
      when Protocol::BasicMeasurement
        new(
          distance: value.distance,
          tilt: value.inclination_deg.to_f64,
          direction: degrees(value.direction),
          unit_code: value.distance_unit.value,
          sequence: value.counter,
        )
      when Float32
        return nil unless event.characteristic.distance?
        new(distance: value)
      end
    end

    # Decode raw characteristic bytes directly (used for a stored measurement).
    def self.from_bytes(characteristic : Protocol::Characteristic, data : Bytes) : Reading?
      event = Protocol.decode(characteristic.uuid, data)
      event.try { |decoded| from_event(decoded) }
    end

    # `radians` as degrees, rounded to a sane display precision.
    def self.degrees(radians : Float32) : Float64
      (radians.to_f64 * 180.0 / Math::PI).round(4)
    end

    # The same reading expressed in the formatter's units.
    def format(formatter : Formatter = Formatter.new) : String
      text = formatter.format_distance(@distance)
      if tilt = @tilt
        text += " · tilt #{format_degrees(tilt)}"
      end
      text
    end

    def to_s(io : IO) : Nil
      io << format
    end

    private def format_degrees(value : Float64) : String
      "%.2f°" % value
    end
  end
end
