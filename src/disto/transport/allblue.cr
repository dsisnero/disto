require "../protocol"
require "../transport"
require "./allblue_ffi"

# Cross-platform BLE transport backed by ALLBlue's C11 ABI.
#
# The C shim (`shims/allblue_shim.c`) owns discovery callbacks; Crystal only
# polls opaque channel handles and byte buffers, so no Crystal code runs on an
# allblue driver thread.
#
# Build with `-Dallblue` and the vendored library:
#   make build-allblue
#   DISTO_TRANSPORT=allblue ./bin/disto-allblue scan 10
#
# Pairing/bonding is owned by the OS (BlueZ on Linux, system settings on
# macOS/Windows): allblue does not expose a pairing API.
class Disto::Transport::Allblue < Disto::Transport
  @primary : Void*?
  @device_id : String?
  @channels = {} of String => Void*

  def initialize
    version = LibAllblue.abi_version
    unless version == 1
      raise Error.new("allblue ABI #{version} is not supported (expected 1)")
    end
  end

  def scan(duration : Time::Span, name_prefix : String = "DISTO") : Array(Device)
    status = LibAllblue.scan_start
    check(status, "start discovery") unless status == LibAllblue::STATUS_OK
    sleep duration
    LibAllblue.scan_stop
    devices_from_dump(name_prefix)
  ensure
    LibAllblue.scan_stop
  end

  def connect(address : String, timeout : Time::Span = 30.seconds) : Nil
    disconnect
    channel = Pointer(Void).null
    status = LibAllblue.open_ble(
      address,
      Protocol::SERVICE,
      Protocol::COM_RECEIVE,
      Protocol::BASIC_MEASUREMENT_VALUES,
      timeout.total_milliseconds.to_u32,
      pointerof(channel),
    )
    check(status, "connect #{address}")
    @primary = channel
    @device_id = address
    @channels[Protocol::BASIC_MEASUREMENT_VALUES] = channel
  end

  def disconnect : Nil
    @channels.each_value do |channel|
      LibAllblue.channel_close(channel)
      LibAllblue.channel_free(channel)
    end
    @channels.clear
    @primary = nil
    @device_id = nil
  rescue
  end

  def connected? : Bool
    primary = @primary
    return false unless primary
    LibAllblue.channel_state(primary) == LibAllblue::STATE_CONNECTED
  rescue
    false
  end

  # Open an additional byte-stream channel for one notify/indicate
  # characteristic. Characteristics that cannot notify simply stay unopened.
  def subscribe(uuid : String) : Nil
    uuid = uuid.downcase
    return if @channels.has_key?(uuid)
    device_id = @device_id
    return unless device_id

    channel = Pointer(Void).null
    status = LibAllblue.open_ble(
      device_id,
      Protocol::SERVICE,
      Protocol::COM_RECEIVE,
      uuid,
      10_000_u32,
      pointerof(channel),
    )
    @channels[uuid] = channel if status == LibAllblue::STATUS_OK
  rescue
    # Read-only or non-notifiable characteristic; nothing to subscribe.
  end

  def write(uuid : String, data : Bytes) : Nil
    channel = @primary || raise Error.new("not connected")
    status = LibAllblue.write_characteristic(
      channel,
      uuid,
      1,
      LibAllblue::WRITE_CHUNKED,
      data.to_unsafe,
      data.size.to_u64,
    )
    check(status, "write #{uuid}")
  end

  def read(uuid : String, timeout : Time::Span = 7.5.seconds) : Bytes?
    channel = @primary || raise Error.new("not connected")
    capacity = 64

    loop do
      buffer = Bytes.new(capacity)
      got = LibC::SizeT.new(0)
      status = LibAllblue.read_characteristic(
        channel,
        service_for(uuid),
        uuid,
        buffer,
        capacity.to_u64,
        timeout.total_milliseconds.to_u32,
        pointerof(got),
      )

      if status == LibAllblue::STATUS_PACKET_TOO_BIG
        capacity = got.to_i > 0 ? got.to_i : capacity * 2
        next if capacity <= 1_048_576
      end

      check(status, "read #{uuid}")
      return nil if got == 0
      return buffer[0, got.to_i]
    end
  end

  def receive(timeout : Time::Span = 1.second) : Notification?
    deadline = Time.instant + timeout

    loop do
      break if Time.instant >= deadline

      @channels.each do |uuid, channel|
        remaining = (deadline - Time.instant).total_milliseconds.to_i.clamp(1, 20)
        buffer = Bytes.new(4096)
        got = LibC::SizeT.new(0)
        status = LibAllblue.channel_read(channel, buffer, buffer.size.to_u64,
          remaining.to_u32, pointerof(got))

        case status
        when LibAllblue::STATUS_OK
          return Notification.new(uuid, buffer[0, got.to_i]) if got > 0
        when LibAllblue::STATUS_TIMEOUT
          # idle
        when LibAllblue::STATUS_DISCONNECTED
          raise Error.new("allblue link lost")
        else
          check(status, "receive #{uuid}")
        end
      end

      sleep 5.milliseconds
    end

    nil
  end

  def close : Nil
    disconnect
  end

  # allblue leaves pairing to the operating system.
  def bonded?(address : String) : Bool
    true
  end

  def pair(address : String) : Bool
    true
  end

  # Device Information and Battery are separate GATT services.
  private def service_for(uuid : String) : String
    case uuid.downcase
    when Protocol::BATTERY_LEVEL
      "0000180f-0000-1000-8000-00805f9b34fb"
    when Protocol::MANUFACTURER_NAME, Protocol::PNP_ID
      "0000180a-0000-1000-8000-00805f9b34fb"
    else
      Protocol::SERVICE
    end
  end

  private def devices_from_dump(name_prefix : String) : Array(Device)
    capacity = 64 * 1024

    loop do
      buffer = Bytes.new(capacity)
      needed = LibAllblue.dump_devices(buffer, capacity.to_u64)
      if needed > capacity
        capacity = needed.to_i
        next if capacity <= 8 * 1024 * 1024
      end
      text = needed > 0 ? String.new(buffer[0, needed.to_i]) : ""
      return parse_devices(text, name_prefix)
    end
  end

  private def parse_devices(text : String, name_prefix : String) : Array(Device)
    devices = [] of Device
    text.each_line do |line|
      parts = line.split('\t', 5)
      next if parts.size < 5
      id = parts[0]
      next if id.empty?

      name = parts[1]
      rssi = parts[2].to_i16?
      rssi = nil if rssi == Int16::MIN
      services = parts[4].split(',').compact_map do |uuid|
        uuid.empty? ? nil : uuid.downcase
      end

      matches = name_prefix.empty? ||
                (name && name.upcase.includes?(name_prefix.upcase)) ||
                services.includes?(Protocol::SERVICE)
      next unless matches
      devices << Device.new(id, name.empty? ? nil : name, rssi, services)
    end
    devices
  end

  private def check(status : Int32, context : String) : Nil
    return if status == LibAllblue::STATUS_OK
    message = LibAllblue.last_error_message
    text = message.null? ? "" : String.new(message)
    raise Error.new("#{context}: #{text} (status #{status})")
  end
end
