require "../spec_helper"
require "../../src/disto/transport/fake"

private IDLE_MEASUREMENT = Bytes[
  0xf4, 0xdb, 0xb7, 0x40,
  0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00,
  0x09, 0x00,
  0x18, 0x00,
  0x00, 0x00,
  0x20, 0xc0,
]

private LEGACY_DISTANCE = Bytes[0x00, 0x00, 0x80, 0x3f] # 1.0 m

private def fake_session(model : String? = nil,
                         family : Disto::Profile::Family? = nil)
  transport = Disto::Transport::Fake.new
  transport.read_values[Disto::Protocol::MODEL_NAME] = model.to_slice if model
  session = Disto::Session.open("AA:BB:CC:DD:EE:FF", transport, family)
  {session, transport}
end

private def commands(transport : Disto::Transport::Fake) : Array(String)
  transport.written.map { |(_, data)| String.new(data) }
end

describe Disto::Session do
  describe "modern (X-series)" do
    it "identifies the device from MODEL_NAME" do
      session, _ = fake_session("X4-1")
      session.model.should eq("X4-1")
      session.display_model.should eq("X4-1")
      session.profile.modern?.should be_true
      session.laser?.should be_false
      session.tilt?.should be_true
    end

    it "subscribes to the 20-byte packet and battery" do
      _, transport = fake_session("X4-1")
      transport.subscribed.should contain(Disto::Protocol::BASIC_MEASUREMENT_VALUES)
      transport.subscribed.should contain(Disto::Protocol::BATTERY_LEVEL)
      transport.subscribed.should_not contain(Disto::Protocol::DISTANCE_DISPLAY_UNIT)
    end

    it "runs the official startup sequence, CRLF framed" do
      _, transport = fake_session("X4-1")
      commands(transport).should eq([
        "getSoftwareVersion app\r\n",
        "raiseEvent 300\r\n",
        "raiseEvent 100\r\n",
      ])
    end

    it "triggers with raiseEvent and returns a normalized Reading" do
      session, transport = fake_session("X4-1")
      transport.push_measurement(IDLE_MEASUREMENT)

      reading = session.measure?(1.second).not_nil!
      reading.distance.should be_close(5.7458_f32, 0.001_f32)
      reading.tilt.should eq(0.0)
      reading.unit_code.should eq(9_u16)
      commands(transport).last.should eq("raiseEvent 10\r\n")
    end

    it "reads the stored measurement without triggering" do
      session, transport = fake_session("X4-1")
      transport.read_values[Disto::Protocol::BASIC_MEASUREMENT_VALUES] = IDLE_MEASUREMENT

      session.read_reading.not_nil!.distance.should be_close(5.7458_f32, 0.001_f32)
      commands(transport).last.should eq("raiseEvent 100\r\n") # startup only
    end

    it "refuses remote laser control with a clear error" do
      session, _ = fake_session("X4-1")
      expect_raises(Disto::Unsupported, /no remote laser control/) do
        session.laser(true)
      end
    end
  end

  describe "legacy (D-series)" do
    it "identifies a D-series device" do
      session, _ = fake_session("D110")
      session.profile.legacy?.should be_true
      session.laser?.should be_true
      session.tilt?.should be_false
    end

    it "subscribes to the scalar characteristics" do
      _, transport = fake_session("D2")
      transport.subscribed.should contain(Disto::Protocol::DISTANCE)
      transport.subscribed.should contain(Disto::Protocol::DISTANCE_DISPLAY_UNIT)
      transport.subscribed.should_not contain(Disto::Protocol::BASIC_MEASUREMENT_VALUES)
    end

    it "starts up without raiseEvent commands" do
      _, transport = fake_session("D2")
      commands(transport).should eq(["getSoftwareVersion"])
    end

    it "triggers with the bare 'g' command and normalizes the scalar packet" do
      session, transport = fake_session("D2")
      transport.push(Disto::Protocol::DISTANCE, LEGACY_DISTANCE)

      reading = session.measure?(1.second).not_nil!
      reading.distance.should eq(1.0_f32)
      reading.tilt.should be_nil
      commands(transport).last.should eq("g")
    end

    it "controls the laser with 'o'/'p'" do
      session, transport = fake_session("D2")
      session.laser(true)
      session.laser(false)
      commands(transport).last(2).should eq(["o", "p"])
    end

    it "reads the stored scalar distance" do
      session, transport = fake_session("D2")
      transport.read_values[Disto::Protocol::DISTANCE] = LEGACY_DISTANCE
      session.read_reading.not_nil!.distance.should eq(1.0_f32)
    end
  end

  describe "unknown models" do
    it "defaults to the modern dialect when MODEL_NAME is unreadable" do
      session, transport = fake_session(nil)
      session.profile.unknown?.should be_true
      transport.subscribed.should contain(Disto::Protocol::BASIC_MEASUREMENT_VALUES)
      expect_raises(Disto::Unsupported) { session.laser(true) }
    end

    it "accepts a forced family for units without a model name" do
      session, _ = fake_session(nil, Disto::Profile::Family::Legacy)
      session.profile.legacy?.should be_true
      session.laser?.should be_true
    end
  end

  describe "release" do
    it "releases the device on #release" do
      session, transport = fake_session("X4-1")
      session.release

      transport.released.should eq(["AA:BB:CC:DD:EE:FF"])
      transport.connected_address.should be_nil
    end

    it "is safe to release twice" do
      session, _transport = fake_session("X4-1")
      session.release
      session.release # must not raise
    end

    it "releases when the block form returns" do
      transport = Disto::Transport::Fake.new
      transport.read_values[Disto::Protocol::MODEL_NAME] = "X4-1".to_slice

      model = nil
      Disto::Session.open("AA:BB:CC:DD:EE:FF", transport) do |session|
        model = session.model
        transport.connected_address.should eq("AA:BB:CC:DD:EE:FF")
      end

      model.should eq("X4-1")
      transport.released.should eq(["AA:BB:CC:DD:EE:FF"])
      transport.connected_address.should be_nil
    end

    it "releases when the block raises" do
      transport = Disto::Transport::Fake.new

      expect_raises(Exception, "boom") do
        Disto::Session.open("AA:BB:CC:DD:EE:FF", transport) { raise "boom" }
      end

      transport.released.should eq(["AA:BB:CC:DD:EE:FF"])
      transport.connected_address.should be_nil
    end
  end

  describe "discovery and lifecycle" do
    it "connects to the strongest DISTO when no identifier is given" do
      transport = Disto::Transport::Fake.new
      transport.scan_result = [
        Disto::Device.new("uuid-weak", "DISTO X4", -80_i16),
        Disto::Device.new("uuid-strong", "DISTO X4", -40_i16),
      ]

      session = Disto::Session.open(nil, transport)
      session.id.should eq("uuid-strong")
      transport.connected_address.should eq("uuid-strong")
      session.close
      transport.connected_address.should be_nil
    end

    it "raises a discoverable error when nothing is found" do
      transport = Disto::Transport::Fake.new
      expect_raises(Disto::Transport::Error, /no DISTO found/) do
        Disto::Session.open(nil, transport)
      end
    end

    it "streams every reading until the link goes idle" do
      session, transport = fake_session("X4-1")
      transport.push_measurement(IDLE_MEASUREMENT)
      transport.push_measurement(IDLE_MEASUREMENT)

      seen = [] of Disto::Reading
      session.stream(5.milliseconds) { |reading| seen << reading }
      seen.size.should eq(2)
    end
  end

  describe "reads" do
    it "exposes manufacturer and battery" do
      session, transport = fake_session("X4-1")
      transport.read_values[Disto::Protocol::MANUFACTURER_NAME] = "Leica Geosystems AG".to_slice
      transport.read_values[Disto::Protocol::BATTERY_LEVEL] = Bytes[42_u8]

      # Startup already ran, so re-read through a fresh session.
      session = Disto::Session.open("AA:BB:CC:DD:EE:FF", transport)
      session.manufacturer.should eq("Leica Geosystems AG")
      session.battery.should eq(42_u8)
    end
  end
end
