require "./protocol"

# Reader for the DISTO's Classic-Bluetooth HID "keyboard mode".
#
# On a PC the X4/X3 send each measurement as keystrokes (it registers as a
# keyboard), rather than over the BLE vendor service. This module reads the
# kernel input events for that keyboard and parses the typed value into metres.
#
# Reading the event device needs permission: either add the user to the
# `input` group, or install a udev rule that grants the active session access
# (see README).
module Disto::HID
  # Linux evdev key codes we care about.
  KEY_ENTER      = 28
  KEY_KPENTER    = 96
  KEY_TAB        = 15
  KEY_BACKSPACE  = 14
  KEY_LEFTSHIFT  = 42
  KEY_RIGHTSHIFT = 54
  EV_KEY         =  1

  DIGITS = {
    2 => '1', 3 => '2', 4 => '3', 5 => '4', 6 => '5',
    7 => '6', 8 => '7', 9 => '8', 10 => '9', 11 => '0',
  }

  # A parsed measurement as typed by the device.
  record Measurement, text : String, metres : Float64

  # Parse the strings the DISTO types, e.g.:
  #   1'10'' 7/8       (feet, inches, fraction)
  #   1.234 m
  #   1234 mm
  #   4,5 m            (comma decimal separator)
  module Parser
    FEET_INCH = /(\d+)\s*'\s*(\d+)\s*(?:''|")\s*(?:(\d+)\s*\/\s*(\d+))?/
    NUMBER    = /(-?\d+(?:[.,]\d+)?)\s*(mm|cm|m|ft|in|yd)?/i

    def self.parse(text : String) : Float64?
      value = text.strip
      return nil if value.empty?

      if match = value.match(FEET_INCH)
        feet = match[1].to_f64
        inches = match[2].to_f64
        fraction = 0.0
        if numerator = match[3]?
          denominator = match[4]?.try(&.to_f64) || 1.0
          fraction = numerator.to_f64 / denominator
        end
        return (feet * 12.0 + inches + fraction) * 0.0254
      end

      match = value.match(NUMBER)
      return nil unless match

      number = match[1].gsub(',', '.').to_f64
      case (match[2]? || "m").downcase
      when "mm" then number / 1000.0
      when "cm" then number / 100.0
      when "m"  then number
      when "ft" then number * 0.3048
      when "in" then number * 0.0254
      when "yd" then number * 0.9144
      else           number
      end
    end
  end

  class Reader
    getter path : String

    def initialize(path : String? = nil)
      @path = path || self.class.find_device
    end

    # Locate the event device whose name contains DISTO.
    def self.find_device : String
      Dir.glob("/sys/class/input/event*").each do |event_path|
        name_path = File.join(event_path, "device/name")
        next unless File.exists?(name_path)
        name = File.read(name_path).strip
        next unless name.upcase.includes?("DISTO")
        return "/dev/input/#{File.basename(event_path)}"
      end
      raise "no DISTO input device found (is keyboard mode connected?)"
    end

    # Block and yield each measurement parsed from the keystrokes.
    def each_measurement(&block : Measurement ->) : Nil
      File.open(@path, "rb") do |io|
        io.read_timeout = 0.3.seconds
        shift = false
        buffer = ""
        last_key = Time.instant

        loop do
          begin
            type, code, value = read_event(io)
          rescue IO::TimeoutError
            # No keystrokes for a while: the device may not send a terminator.
            if !buffer.empty? && Time.instant - last_key > 0.25.seconds
              emit(buffer, &block)
              buffer = ""
            end
            next
          end

          next unless type == EV_KEY

          if code == KEY_LEFTSHIFT || code == KEY_RIGHTSHIFT
            shift = value != 0
            next
          end
          next unless value == 1 # press only

          case code
          when KEY_ENTER, KEY_KPENTER, KEY_TAB
            emit(buffer, &block)
            buffer = ""
          when KEY_BACKSPACE
            buffer = buffer[0...-1] unless buffer.empty?
          else
            if char = self.class.char_for(code, shift)
              buffer += char
              last_key = Time.instant
            end
          end
        end
      end
    end

    private def emit(text : String, & : Measurement ->) : Nil
      text = text.strip
      return if text.empty?
      metres = Parser.parse(text)
      return if metres.nil?
      yield Measurement.new(text, metres)
    end

    private def read_event(io : IO) : Tuple(UInt16, UInt16, Int32)
      bytes = Bytes.new(24)
      io.read_fully(bytes)
      type = IO::ByteFormat::SystemEndian.decode(UInt16, bytes[16, 2])
      code = IO::ByteFormat::SystemEndian.decode(UInt16, bytes[18, 2])
      value = IO::ByteFormat::SystemEndian.decode(Int32, bytes[20, 4])
      {type, code, value}
    end

    def self.char_for(code : UInt16, shift : Bool) : Char?
      if char = DIGITS[code.to_i]?
        return char
      end
      case code.to_i
      when 40 then shift ? '"' : '\''
      when 41 then shift ? '~' : '`'
      when 51 then shift ? '<' : ','
      when 52 then shift ? '>' : '.'
      when 53 then shift ? '?' : '/'
      when 12 then shift ? '_' : '-'
      when 13 then shift ? '+' : '='
      when 39 then shift ? ':' : ';'
      when 43 then shift ? '|' : '\\'
      when 26 then shift ? '{' : '['
      when 27 then shift ? '}' : ']'
      when 57 then ' '
      when 55 then '*'
      when 74 then '-'
      when 78 then '+'
      when 83 then '.'
      end
    end
  end
end
