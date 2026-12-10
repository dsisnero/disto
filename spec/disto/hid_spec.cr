require "../spec_helper"

describe Disto::HID::Parser do
  it "parses feet, inches and a fraction" do
    Disto::HID::Parser.parse("1'10'' 7/8").not_nil!.should be_close(0.581025, 0.0001)
    Disto::HID::Parser.parse("4'2'' 9/16").not_nil!.should be_close(1.2842875, 0.0001)
    Disto::HID::Parser.parse("8'9'' 3/4").not_nil!.should be_close(2.68605, 0.0001)
  end

  it "parses feet and inches without a fraction" do
    Disto::HID::Parser.parse("2'6\"").not_nil!.should be_close(0.762, 0.0001)
  end

  it "parses metric values and units" do
    Disto::HID::Parser.parse("1.234 m").not_nil!.should be_close(1.234, 0.0001)
    Disto::HID::Parser.parse("1234 mm").not_nil!.should be_close(1.234, 0.0001)
    Disto::HID::Parser.parse("4,5 m").not_nil!.should be_close(4.5, 0.0001)
  end

  it "assumes metres when no unit is present" do
    Disto::HID::Parser.parse("1.234").not_nil!.should be_close(1.234, 0.0001)
  end
end
