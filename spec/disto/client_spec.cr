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

private def fake_client : {Disto::Client, Disto::Transport::Fake}
  transport = Disto::Transport::Fake.new
  {Disto::Client.new(transport), transport}
end

describe Disto::Client do
  it "subscribes to the measurement characteristics on connect" do
    client, transport = fake_client
    client.connect("AA:BB:CC:DD:EE:FF")

    transport.connected_address.should eq("AA:BB:CC:DD:EE:FF")
    transport.subscribed.should contain(Disto::Protocol::BASIC_MEASUREMENT_VALUES)
    transport.subscribed.should contain(Disto::Protocol::DISTANCE)
    transport.subscribed.should contain(Disto::Protocol::INCLINATION)
  end

  it "releases the device by address, clearing the cached address" do
    client, transport = fake_client
    client.connect("AA:BB:CC:DD:EE:FF")
    client.release

    transport.released.should eq(["AA:BB:CC:DD:EE:FF"])
    transport.connected_address.should be_nil
    client.address.should be_nil
  end

  it "sends the official startup sequence, CRLF framed" do
    client, transport = fake_client
    client.connect("AA:BB:CC:DD:EE:FF")
    client.startup

    commands = transport.written
      .select { |(uuid, _)| uuid == Disto::Protocol::COMMAND }
      .map { |(_, data)| String.new(data) }

    commands.should eq([
      "getSoftwareVersion app\r\n",
      "raiseEvent 100\r\n",
      "raiseEvent 300\r\n",
    ])
  end

  it "frames arbitrary commands" do
    client, transport = fake_client
    client.send_command("getDiscoStatus")

    uuid, data = transport.written.last
    uuid.should eq(Disto::Protocol::COMMAND)
    String.new(data).should eq("getDiscoStatus\r\n")
  end

  it "decodes a measurement notification" do
    client, transport = fake_client
    transport.push_measurement(IDLE_MEASUREMENT)

    measurement = client.measurement(1.second).not_nil!
    measurement.distance.should be_close(5.7458_f32, 0.001_f32)
    measurement.counter.should eq(32_u16)
  end

  it "returns nil when no measurement arrives" do
    client, _ = fake_client
    client.measurement(10.milliseconds).should be_nil
  end

  it "exposes typed reads" do
    client, transport = fake_client
    transport.read_values[Disto::Protocol::MODEL_NAME] = "DISTO X4".to_slice
    transport.read_values[Disto::Protocol::BATTERY_LEVEL] = Bytes[87_u8]

    client.model_name.should eq("DISTO X4")
    client.battery_level.should eq(87_u8)
  end
end
