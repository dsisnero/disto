require "./protocol"

module Disto
  # Which DISTO protocol dialect a device speaks.
  #
  # The range is **not** uniform. Two dialects are documented from real devices
  # and third-party clients (d2relay, FablabPPR/leica-disto-transfer):
  #
  # * **Legacy** (D1, D110, D2 family): a scalar distance notification
  #   (`0101`) plus separate unit/inclination characteristics, and single-letter
  #   ASCII commands on `0109` - `g` measure, `gi` measure with angle, `o` laser
  #   on, `p` laser off. No CRLF terminator.
  # * **Modern** (X3, X4, X6): one 20-byte `010d` packet carrying distance, tilt,
  #   direction and unit codes, and `raiseEvent N` text commands on `0120`
  #   (falling back to `0109` when present), CRLF-terminated.
  #
  # `Profile` is the only place that knows these differences, so `Session` and
  # every caller can treat devices uniformly. Detection uses the `MODEL_NAME`
  # characteristic (`010c`); when it cannot be read the profile is `Unknown` and
  # behaves like the modern dialect, which is also the safe choice for the
  # X-series devices that dominate current sales.
  class Profile
    # Protocol dialect. `Unknown` means "model name unreadable": measurements
    # are accepted from both layouts and commands use the modern dialect.
    enum Family
      Legacy
      Modern
      Unknown

      # Parse `--family legacy|modern|unknown` (and crude aliases).
      def self.parse?(value : String) : Family?
        case value.downcase.strip
        when "legacy", "d", "d-series", "dseries" then Legacy
        when "modern", "x", "x-series", "xseries" then Modern
        when "unknown", "auto"                    then Unknown
        else                                           nil
        end
      end
    end

    # Model prefixes whose GATT layout and command dialect are verified.
    LEGACY_PREFIXES = {"D1", "D2"}
    # X-series models share the 20-byte packet and `raiseEvent` commands.
    # Verified on X3-1 and X4-1; X1/X6 are presumed identical.
    MODERN_PREFIXES = {"X"}

    getter model : String?
    getter family : Family

    def initialize(@model : String?, @family : Family)
    end

    # Resolve a device from the string it reports on `MODEL_NAME`.
    def self.for_model(model : String?) : Profile
      name = model.to_s.strip.upcase
      family =
        if LEGACY_PREFIXES.any? { |prefix| name.starts_with?(prefix) }
          Family::Legacy
        elsif MODERN_PREFIXES.any? { |prefix| name.starts_with?(prefix) }
          Family::Modern
        else
          Family::Unknown
        end
      new(model, family)
    end

    # Force the legacy dialect for units that do not report a model name.
    def self.legacy(model : String? = nil) : Profile
      new(model, Family::Legacy)
    end

    # Force the modern dialect.
    def self.modern(model : String? = nil) : Profile
      new(model, Family::Modern)
    end

    def legacy? : Bool
      @family.legacy?
    end

    def modern? : Bool
      @family.modern?
    end

    def unknown? : Bool
      @family.unknown?
    end

    # Whether commands are `raiseEvent N` text (modern) rather than
    # single-letter serial commands (legacy).
    def raise_events? : Bool
      !legacy?
    end

    # --- capabilities -----------------------------------------------------

    # Remote laser control is only documented for the legacy command set.
    # On X-series firmware the letters are rejected and no replacement is known.
    def laser? : Bool
      legacy?
    end

    # Tilt arrives in the measurement packet only on the modern dialect; the
    # legacy dialect reports inclination on a separate characteristic that is
    # not correlated with a distance.
    def tilt? : Bool
      !legacy?
    end

    # Compass/azimuth direction, modern dialect only.
    def direction? : Bool
      !legacy?
    end

    # --- characteristics --------------------------------------------------

    # Characteristics to subscribe to, in preference order.
    def measurement_characteristics : Array(Protocol::Characteristic)
      chars = if legacy?
                [
                  Protocol::Characteristic::Distance,
                  Protocol::Characteristic::DistanceDisplayUnit,
                  Protocol::Characteristic::Inclination,
                  Protocol::Characteristic::InclinationDisplayUnit,
                ]
              else
                # The X-series GATT table (verified on X4-1 firmware 1.2.1.49 and
                # on the updated firmware that reports itself as X3-1): the
                # scalar `0101`-`0108` characteristics do not exist, and
                # `0121`/`0120` are write-only.
                [
                  Protocol::Characteristic::BasicMeasurementValues,
                  Protocol::Characteristic::P2pMeasurements,
                  Protocol::Characteristic::ImuQuaternion,
                  Protocol::Characteristic::ImuAccAndRot,
                  Protocol::Characteristic::Magnetometer,
                  Protocol::Characteristic::ComTransmit,
                  Protocol::Characteristic::ComEvent,
                ]
              end
      chars << Protocol::Characteristic::BatteryLevel unless chars.includes?(Protocol::Characteristic::BatteryLevel)
      chars
    end

    # Command characteristics to try, in order. The X-series answers on `0120`
    # and may also expose the legacy `0109`; the D-series only has `0109`.
    def command_characteristics : Array(Protocol::Characteristic)
      if legacy?
        [Protocol::Characteristic::Command]
      else
        [Protocol::Characteristic::Command, Protocol::Characteristic::ComReceive]
      end
    end

    # Whether commands are terminated with CRLF. The legacy serial dialect takes
    # the bare ASCII byte; the modern dialect expects CRLF.
    def crlf? : Bool
      !legacy?
    end

    # Serialize a command for the wire according to this dialect.
    def frame(command : String) : Bytes
      crlf? ? Protocol::Command.frame(command) : command.to_slice
    end

    # --- command vocabulary -----------------------------------------------

    # Trigger one distance measurement.
    def measure_command : String
      legacy? ? "g" : Protocol::Command::TRIGGER
    end

    # Trigger a distance-plus-angle measurement, when the dialect has one.
    def measure_with_angle_command : String?
      legacy? ? "gi" : nil
    end

    def laser_on_command : String?
      legacy? ? "o" : nil
    end

    def laser_off_command : String?
      legacy? ? "p" : nil
    end

    # Ask the device to keep streaming measurements (X3 needs this).
    def enable_reporting_command : String?
      legacy? ? nil : Protocol::Command::ENABLE_REPORTING
    end

    # Enter app/base mode (X-series).
    def app_mode_command : String?
      legacy? ? nil : Protocol::Command::START_BASE_MODE
    end

    def version_command : String
      legacy? ? Protocol::Command::GET_SOFTWARE_VERSION : Protocol::Command::GET_SOFTWARE_VERSION_APP
    end

    # Commands the official app sends right after subscribing, in order. The
    # device enters app/base mode first (`300`) and only then enables the
    # measurement stream (`100`): sending `100` before `300` leaves reporting
    # off, because entering base mode resets it (observed on the X-series
    # firmware that reports itself as X3-1).
    def startup_commands : Array(String)
      [version_command, app_mode_command, enable_reporting_command].compact
    end

    def to_s(io : IO) : Nil
      io << (@model || "unknown model")
      io << " ("
      io << @family.to_s.downcase
      io << " protocol)"
    end
  end
end
