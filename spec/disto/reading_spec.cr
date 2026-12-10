require "../spec_helper"

describe Disto::Reading do
  # Real X-series packet captured while idle (5.7458 m, unit code 9).
  idle = Bytes[
    0xf4, 0xdb, 0xb7, 0x40,
    0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00,
    0x09, 0x00,
    0x18, 0x00,
    0x00, 0x00,
    0x20, 0xc0,
  ]

  # Real X-series packet captured with the tilt display enabled (2.672 deg).
  tilted = Bytes[
    0x40, 0x8c, 0xb1, 0x40,
    0x70, 0xe5, 0x3e, 0x3d,
    0x00, 0x00, 0x00, 0x00,
    0x09, 0x00, 0x18, 0x00, 0x00, 0x00,
    0x22, 0xc0,
  ]

  it "normalizes the modern 20-byte packet" do
    reading = Disto::Protocol.decode(Disto::Protocol::BASIC_MEASUREMENT_VALUES, tilted)
      .try { |event| Disto::Reading.from_event(event) }.not_nil!
    reading.distance.should be_close(5.5484_f32, 0.001_f32)
    reading.tilt.not_nil!.should be_close(2.672, 0.01)
    reading.unit_code.should eq(9_u16)
    reading.sequence.should eq(34_u16)
  end

  it "keeps tilt as zero when the device is level, not nil" do
    reading = Disto::Protocol.decode(Disto::Protocol::BASIC_MEASUREMENT_VALUES, idle)
      .try { |event| Disto::Reading.from_event(event) }.not_nil!
    reading.tilt.should eq(0.0)
    reading.direction.should eq(0.0)
  end

  it "normalizes the legacy scalar distance" do
    reading = Disto::Protocol.decode(Disto::Protocol::DISTANCE, Bytes[0x00, 0x00, 0x80, 0x3f])
      .try { |event| Disto::Reading.from_event(event) }.not_nil!
    reading.distance.should eq(1.0_f32)
    # Not supported by the legacy layout: absent, never faked as zero.
    reading.tilt.should be_nil
    reading.direction.should be_nil
    reading.unit_code.should be_nil
  end

  it "ignores non-measurement events" do
    event = Disto::Protocol.decode(Disto::Protocol::BATTERY_LEVEL, Bytes[87_u8]).not_nil!
    Disto::Reading.from_event(event).should be_nil

    unit = Disto::Protocol.decode(Disto::Protocol::DISTANCE_DISPLAY_UNIT, Bytes[9, 0]).not_nil!
    Disto::Reading.from_event(unit).should be_nil
  end

  it "decodes raw characteristic bytes" do
    reading = Disto::Reading.from_bytes(
      Disto::Protocol::Characteristic::BasicMeasurementValues, idle
    ).not_nil!
    reading.distance.should be_close(5.7458_f32, 0.001_f32)
  end

  it "formats in the requested display unit" do
    reading = Disto::Reading.new(2.4638_f32)
    reading.format(Disto::Formatter.new(Disto::Units::Metres, 3)).should eq("2.464 m")
    reading.format(Disto::Formatter.new(Disto::Units::Millimetres, 0)).should eq("2464 mm")
    reading.format.to_s.should eq("2.464 m")
  end

  it "appends tilt when the device reports it" do
    reading = Disto::Reading.new(2.4638_f32, tilt: 2.6719)
    reading.format(Disto::Formatter.new(Disto::Units::Metres, 3)).should eq("2.464 m · tilt 2.67°")
  end
end
