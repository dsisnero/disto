require "../spec_helper"

describe Disto::Formatter do
  it "formats metres with precision" do
    Disto::Formatter.new(Disto::Units::Metres, 2).format_distance(0.816_f32).should eq("0.82 m")
  end

  it "formats millimetres" do
    Disto::Formatter.new(Disto::Units::Millimetres, 1).format_distance(0.815_f32).should eq("815.0 mm")
  end

  it "formats feet and inches" do
    Disto::Formatter.new(Disto::Units::FeetInches, 2).format_distance(0.815_f32).should eq("2' 8.09\"")
  end

  it "parses unit names" do
    Disto::Units.parse?("ft-in").should eq(Disto::Units::FeetInches)
    Disto::Units.parse?("mm").should eq(Disto::Units::Millimetres)
    Disto::Units.parse?("nope").should be_nil
  end
end
