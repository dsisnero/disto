require "../spec_helper"

describe Disto::Profile do
  describe "detection" do
    it "treats the X-series as modern" do
      {"X4-1", "X3-1", "X6", "x4"}.each do |model|
        profile = Disto::Profile.for_model(model)
        profile.modern?.should be_true
        profile.raise_events?.should be_true
      end
    end

    it "treats the D-series as legacy" do
      {"D1", "D110", "D2", "D2G"}.each do |model|
        profile = Disto::Profile.for_model(model)
        profile.legacy?.should be_true
        profile.raise_events?.should be_false
      end
    end

    it "falls back to unknown when there is no model name" do
      {nil, "", "  "}.each do |model|
        profile = Disto::Profile.for_model(model)
        profile.unknown?.should be_true
        # Unknown behaves like the modern dialect: safest default.
        profile.raise_events?.should be_true
        profile.laser?.should be_false
      end
    end

    it "parses a family name for the CLI override" do
      Disto::Profile::Family.parse?("legacy").should eq(Disto::Profile::Family::Legacy)
      Disto::Profile::Family.parse?("X").should eq(Disto::Profile::Family::Modern)
      Disto::Profile::Family.parse?("auto").should eq(Disto::Profile::Family::Unknown)
      Disto::Profile::Family.parse?("nope").should be_nil
    end

    it "keeps the reported model for display" do
      Disto::Profile.for_model("X4-1").to_s.should eq("X4-1 (modern protocol)")
      Disto::Profile.for_model(nil).to_s.should eq("unknown model (unknown protocol)")
    end
  end

  describe "capabilities" do
    it "offers laser control only on the legacy dialect" do
      Disto::Profile.for_model("D2").laser?.should be_true
      Disto::Profile.for_model("X4-1").laser?.should be_false
    end

    it "reports tilt and direction only where the packet carries them" do
      Disto::Profile.for_model("X4-1").tilt?.should be_true
      Disto::Profile.for_model("X4-1").direction?.should be_true
      Disto::Profile.for_model("D2").tilt?.should be_false
      Disto::Profile.for_model("D2").direction?.should be_false
    end
  end

  describe "characteristics" do
    it "subscribes to the 20-byte packet on modern devices" do
      chars = Disto::Profile.for_model("X4-1").measurement_characteristics
      chars.should contain(Disto::Protocol::Characteristic::BasicMeasurementValues)
      chars.should contain(Disto::Protocol::Characteristic::BatteryLevel)
    end

    it "subscribes to the scalar characteristics on legacy devices" do
      chars = Disto::Profile.for_model("D2").measurement_characteristics
      chars.should contain(Disto::Protocol::Characteristic::Distance)
      chars.should contain(Disto::Protocol::Characteristic::DistanceDisplayUnit)
      chars.should_not contain(Disto::Protocol::Characteristic::BasicMeasurementValues)
    end

    it "never duplicates the battery characteristic" do
      chars = Disto::Profile.for_model("X4-1").measurement_characteristics
      chars.count(Disto::Protocol::Characteristic::BatteryLevel).should eq(1)
    end

    it "prefers the legacy command channel on legacy devices" do
      Disto::Profile.for_model("D2").command_characteristics.should eq(
        [Disto::Protocol::Characteristic::Command]
      )
    end

    it "subscribes to the command-reply characteristic on modern devices" do
      # Verified on the updated X-series firmware: commands are ignored and no
      # measurement is emitted unless a client has subscribed to 0121 first.
      # d2relay documents the same ordering requirement for the X3.
      Disto::Profile.for_model("X3-1").measurement_characteristics.should contain(
        Disto::Protocol::Characteristic::ComTransmit
      )
    end

    it "tries both command channels on modern devices" do
      Disto::Profile.for_model("X4-1").command_characteristics.should eq(
        [Disto::Protocol::Characteristic::Command,
         Disto::Protocol::Characteristic::ComReceive]
      )
    end
  end

  describe "dialect" do
    it "uses raiseEvent text commands on modern devices" do
      profile = Disto::Profile.for_model("X4-1")
      profile.measure_command.should eq("raiseEvent 10")
      profile.enable_reporting_command.should eq("raiseEvent 100")
      profile.app_mode_command.should eq("raiseEvent 300")
      profile.version_command.should eq("getSoftwareVersion app")
      profile.laser_on_command.should be_nil
    end

    it "uses the serial letter set on legacy devices" do
      profile = Disto::Profile.for_model("D110")
      profile.measure_command.should eq("g")
      profile.measure_with_angle_command.should eq("gi")
      profile.laser_on_command.should eq("o")
      profile.laser_off_command.should eq("p")
      profile.enable_reporting_command.should be_nil
      profile.app_mode_command.should be_nil
      profile.version_command.should eq("getSoftwareVersion")
    end

    it "frames commands with CRLF only on the modern dialect" do
      String.new(Disto::Profile.for_model("X4-1").frame("raiseEvent 10")).should eq("raiseEvent 10\r\n")
      String.new(Disto::Profile.for_model("D2").frame("o")).should eq("o")
    end

    it "builds a startup sequence per dialect" do
      Disto::Profile.for_model("X4-1").startup_commands.should eq(
        ["getSoftwareVersion app", "raiseEvent 300", "raiseEvent 100"]
      )
      Disto::Profile.for_model("D2").startup_commands.should eq(["getSoftwareVersion"])
    end
  end
end
