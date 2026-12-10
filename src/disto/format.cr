require "./protocol"

module Disto
  # Display units for distances. The device always sends metres; conversion is
  # purely for presentation. (Hardware accuracy, ±1 mm, is fixed by the DISTO.)
  enum Units
    Metres
    Millimetres
    Centimetres
    Feet
    Inches
    FeetInches

    def self.parse?(value : String) : Units?
      case value.downcase
      when "m", "meter", "meters", "metre", "metres"                      then Metres
      when "mm", "millimeter", "millimeters", "millimetre", "millimetres" then Millimetres
      when "cm", "centimeter", "centimeters", "centimetre", "centimetres" then Centimetres
      when "ft", "foot", "feet"                                           then Feet
      when "in", "inch", "inches"                                         then Inches
      when "ft-in", "ftin", "feet-inches"                                 then FeetInches
      else                                                                     nil
      end
    end

    def self.names : Array(String)
      %w[m mm cm ft in ft-in]
    end
  end

  class Formatter
    getter units : Units
    getter precision : Int32

    def initialize(@units : Units = Units::Metres, @precision : Int32 = 3)
      @precision = @precision.clamp(0, 6)
    end

    def format_distance(metres : Float32) : String
      case @units
      when Units::Metres
        "#{decimal(metres, @precision)} m"
      when Units::Millimetres
        "#{decimal(metres * 1000_f32, @precision)} mm"
      when Units::Centimetres
        "#{decimal(metres * 100_f32, @precision)} cm"
      when Units::Feet
        "#{decimal(metres / 0.3048_f32, @precision)} ft"
      when Units::Inches
        "#{decimal(metres / 0.0254_f32, @precision)} in"
      when Units::FeetInches
        total_inches = metres / 0.0254_f32
        feet = (total_inches / 12_f32).floor
        inches = total_inches - feet * 12_f32
        "#{feet.to_i}' #{decimal(inches, @precision)}\""
      else
        raise "unreachable"
      end
    end

    def format_measurement(m : Protocol::BasicMeasurement) : String
      "#{format_distance(m.distance)} · tilt #{decimal(m.inclination_deg, 2)}°"
    end

    private def decimal(value : Float32, digits : Int32) : String
      ("%.#{digits}f" % value.to_f64)
    end
  end
end
