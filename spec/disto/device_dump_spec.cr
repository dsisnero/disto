require "../spec_helper"

describe Disto::DeviceDump do
  it "parses a tab-separated device line" do
    text = "F8:85:5C:59:F6:31\tDISTO X4 0740471\t-52\t1\t" \
           "#{Disto::Protocol::SERVICE}\n"

    devices = Disto::DeviceDump.parse(text)

    devices.size.should eq(1)
    device = devices.first
    device.address.should eq("F8:85:5C:59:F6:31")
    device.name.should eq("DISTO X4 0740471")
    device.rssi.should eq(-52)
    device.service_uuids.should eq([Disto::Protocol::SERVICE])
  end

  it "keeps a nameless device that advertises the DISTO service" do
    text = "11:22:33:44:55:66\t\t-\t0\t#{Disto::Protocol::SERVICE}\n"

    devices = Disto::DeviceDump.parse(text)

    devices.size.should eq(1)
    device = devices.first
    device.name.should be_nil
    device.rssi.should be_nil
  end

  it "drops devices that match neither the name nor the service" do
    text = "11:22:33:44:55:66\tKeyboard\t-70\t0\t" \
           "0000180f-0000-1000-8000-00805f9b34fb\n"

    Disto::DeviceDump.parse(text).should be_empty
  end

  it "ignores blank and malformed lines" do
    text = "\nnot-a-device\nAA:BB:CC:DD:EE:FF\tDISTO X3\t-60\t0\t\n"

    devices = Disto::DeviceDump.parse(text)

    devices.size.should eq(1)
    devices.first.address.should eq("AA:BB:CC:DD:EE:FF")
  end

  it "honours an explicit name prefix" do
    text = "AA:BB:CC:DD:EE:FF\tLeica DISTO X4\t-40\t0\t\n"

    Disto::DeviceDump.parse(text, "leica").size.should eq(1)
    Disto::DeviceDump.parse(text, "DISTO").size.should eq(1)
    Disto::DeviceDump.parse(text, "foo").size.should eq(0)
  end
end
