require "../spec_helper"

describe Disto::Protocol do
  describe "UUIDs" do
    it "shares the DISTO base" do
      Disto::Protocol::SERVICE.should eq("3ab10100-f831-4395-b29d-570977d5bf94")
      Disto::Protocol::DISTANCE.should eq("3ab10101-f831-4395-b29d-570977d5bf94")
      Disto::Protocol::COMMAND.should eq("3ab10109-f831-4395-b29d-570977d5bf94")
    end

    it "round-trips every characteristic" do
      Disto::Protocol::Characteristic.each do |char|
        Disto::Protocol::Characteristic.from_uuid?(char.uuid).should eq(char)
      end
    end

    it "rejects unknown UUIDs" do
      Disto::Protocol::Characteristic.from_uuid?("00000000-0000-0000-0000-000000000000").should be_nil
    end
  end

  describe "commands" do
    it "frames with CRLF" do
      String.new(Disto::Protocol::Command.frame("getDiscoStatus")).should eq("getDiscoStatus\r\n")
    end

    it "builds raiseEvent" do
      Disto::Protocol::Command.raise_event(300).should eq("raiseEvent 300")
    end
  end

  describe "scalar decoding" do
    it "reads distance as little-endian f32" do
      event = Disto::Protocol.decode(Disto::Protocol::DISTANCE, Bytes[0x00, 0x00, 0x80, 0x3f])
      event.not_nil!.value.should eq(1.0_f32)
    end

    it "rejects short scalar payloads" do
      Disto::Protocol.decode(Disto::Protocol::DISTANCE, Bytes[0, 1, 2]).should be_nil
    end

    it "reads unit codes" do
      event = Disto::Protocol.decode(Disto::Protocol::DISTANCE_DISPLAY_UNIT, Bytes[9, 0])
      event.not_nil!.value.should eq(Disto::Protocol::UnitCode::METRES)
    end

    it "reads battery level" do
      event = Disto::Protocol.decode(Disto::Protocol::BATTERY_LEVEL, Bytes[87_u8])
      event.not_nil!.value.should eq(87_u8)
    end
  end

  describe "BasicMeasurement" do
    # Real packet captured from a D2G while idle.
    idle = Bytes[
      0xf4, 0xdb, 0xb7, 0x40,
      0x00, 0x00, 0x00, 0x00,
      0x00, 0x00, 0x00, 0x00,
      0x09, 0x00,
      0x18, 0x00,
      0x00, 0x00,
      0x20, 0xc0,
    ]

    it "decodes a real idle packet" do
      m = Disto::Protocol::BasicMeasurement.parse(idle).not_nil!
      m.distance.should be_close(5.7458_f32, 0.001_f32)
      m.inclination.should eq(0.0_f32)
      m.direction.should eq(0.0_f32)
      m.distance_unit.should eq(Disto::Protocol::UnitCode::METRES)
      m.inclination_unit.should eq(Disto::Protocol::UnitCode::RADIANS)
      m.direction_unit.should eq(Disto::Protocol::UnitCode.new(0_u16))
      m.counter.should eq(32_u16)
      m.flag_bits.should eq(0b11_u16)
    end

    # Real packet captured with the tilt display enabled.
    tilted = Bytes[
      0x40, 0x8c, 0xb1, 0x40,
      0x70, 0xe5, 0x3e, 0x3d,
      0x00, 0x00, 0x00, 0x00,
      0x09, 0x00, 0x18, 0x00, 0x00, 0x00,
      0x22, 0xc0,
    ]

    it "decodes a real tilted packet" do
      m = Disto::Protocol::BasicMeasurement.parse(tilted).not_nil!
      m.inclination.should be_close(0.04664_f32, 0.0001_f32)
      m.inclination_deg.should be_close(2.672_f32, 0.01_f32)
      m.distance_unit.should eq(Disto::Protocol::UnitCode::METRES)
      m.counter.should eq(34_u16)
    end

    it "treats inclination as radians" do
      bytes = Bytes.new(Disto::Protocol::BasicMeasurement::LEN)
      IO::ByteFormat::LittleEndian.encode(Math::PI.to_f32 / 6, bytes[4, 4])
      m = Disto::Protocol::BasicMeasurement.parse(bytes).not_nil!
      m.inclination_deg.should be_close(30.0_f32, 0.01_f32)
    end

    it "rejects short packets" do
      Disto::Protocol::BasicMeasurement.parse(Bytes.new(Disto::Protocol::BasicMeasurement::LEN - 1)).should be_nil
    end
  end

  describe "plausible?" do
    it "accepts zero and normal floats" do
      Disto::Protocol.plausible?(0.0_f32).should be_true
      Disto::Protocol.plausible?(1.5_f32).should be_true
    end

    it "rejects subnormals and NaN" do
      Disto::Protocol.plausible?(IO::ByteFormat::LittleEndian.decode(Float32, Bytes[0x09, 0x00, 0x18, 0x00])).should be_false
      Disto::Protocol.plausible?(Float32::NAN).should be_false
    end
  end
end
