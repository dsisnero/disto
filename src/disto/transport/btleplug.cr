require "../transport"
require "../device_dump"
require "../protocol"
require "./btleplug_ffi"

# Cross-platform BLE transport backed by btleplug via the `disto_ble` C ABI.
#
# btleplug covers Linux (BlueZ), macOS (CoreBluetooth) and Windows (WinRT). The
# native bridge (`native/disto_ble`) owns a Tokio runtime and buffers
# notifications, so this class only makes blocking calls and never runs Crystal
# code on a native thread.
#
# Build with `-Dbtleplug`:
#   make native
#   make build-btleplug
#   DISTO_TRANSPORT=btleplug ./bin/disto-btleplug scan 10
#
# Pairing/bonding is owned by the operating system (BlueZ on Linux, system
# settings on macOS/Windows); btleplug exposes no pairing API.
class Disto::Transport::Btleplug < Disto::Transport
  @channel : Void*?

  def initialize
    version = LibDistoBle.abi_version
    unless version == LibDistoBle::ABI_VERSION
      raise Error.new(
        "disto_ble ABI #{version} is not supported " \
        "(expected #{LibDistoBle::ABI_VERSION}); run `make native`"
      )
    end
  end

  def scan(duration : Time::Span, name_prefix : String = "DISTO") : Array(Device)
    check(LibDistoBle.scan_start, "start scan")
    sleep duration
    check(LibDistoBle.scan_stop, "stop scan")
    DeviceDump.parse(device_dump, name_prefix)
  ensure
    LibDistoBle.scan_stop
  end

  def connect(address : String, timeout : Time::Span = 30.seconds) : Nil
    disconnect
    channel = Pointer(Void).null
    status = LibDistoBle.connect(
      address,
      timeout.total_milliseconds.to_u32,
      pointerof(channel),
    )
    check(status, "connect #{address}")
    @channel = channel
  end

  def disconnect : Nil
    channel = @channel
    @channel = nil
    return unless channel
    LibDistoBle.channel_free(channel)
  rescue
    # Closing an already-dead link is not an error.
  end

  def connected? : Bool
    channel = @channel
    return false unless channel
    LibDistoBle.is_connected(channel) == 1
  rescue
    false
  end

  def subscribe(uuid : String) : Nil
    channel = @channel || raise Error.new("not connected")
    check(LibDistoBle.subscribe(channel, uuid.downcase), "subscribe #{uuid}")
  end

  def write(uuid : String, data : Bytes) : Nil
    channel = @channel || raise Error.new("not connected")
    status = LibDistoBle.write(
      channel,
      uuid.downcase,
      1,
      data.to_unsafe,
      data.size.to_u64,
    )
    check(status, "write #{uuid}")
  end

  def read(uuid : String, timeout : Time::Span = 7.5.seconds) : Bytes?
    channel = @channel || raise Error.new("not connected")
    capacity = 64

    loop do
      buffer = Bytes.new(capacity)
      got = LibC::SizeT.new(0)
      status = LibDistoBle.read(
        channel,
        uuid.downcase,
        buffer,
        capacity.to_u64,
        timeout.total_milliseconds.to_u32,
        pointerof(got),
      )

      if status == LibDistoBle::STATUS_TOO_SMALL
        capacity = got.to_i > 0 ? got.to_i : capacity * 2
        next if capacity <= 1_048_576
      end

      check(status, "read #{uuid}")
      return nil if got == 0
      return buffer[0, got.to_i]
    end
  end

  def receive(timeout : Time::Span = 1.second) : Notification?
    channel = @channel
    return nil unless channel

    deadline = Time.instant + timeout
    buffer = Bytes.new(4096)
    uuid_buffer = Bytes.new(64)

    loop do
      remaining = deadline - Time.instant
      break if remaining <= Time::Span.zero

      # Block in short slices so the Crystal scheduler can run other fibers.
      slice_ms = remaining.total_milliseconds.to_i.clamp(1, 20)
      got = LibC::SizeT.new(0)
      status = LibDistoBle.next_notification(
        channel,
        buffer,
        buffer.size.to_u64,
        uuid_buffer,
        uuid_buffer.size.to_u64,
        slice_ms.to_u32,
        pointerof(got),
      )

      case status
      when LibDistoBle::STATUS_OK
        return Notification.new(String.new(uuid_buffer.to_unsafe), buffer[0, got.to_i])
      when LibDistoBle::STATUS_TIMEOUT
        Fiber.yield
      when LibDistoBle::STATUS_DISCONNECTED
        return nil
      else
        check(status, "receive")
      end
    end

    nil
  end

  # Connect if needed and return the GATT tree as service -> characteristics.
  def probe(address : String, timeout : Time::Span = 20.seconds) : Array(Tuple(String, Array(String)))
    connect(address, timeout)
    channel = @channel || return [] of Tuple(String, Array(String))

    tree = [] of Tuple(String, Array(String))
    services_dump(channel).each_line do |line|
      parts = line.split('\t', 2)
      next if parts.size < 2
      service = parts[0]
      next if service.empty?
      characteristics = parts[1].split(',').reject(&.empty?)
      tree << {service, characteristics}
    end
    tree
  end

  def close : Nil
    disconnect
  end

  # btleplug has no pairing/trust API; the OS owns the bond.
  def bonded?(address : String) : Bool
    true
  end

  def pair(address : String) : Bool
    true
  end

  # Read the device snapshot twice only when the first buffer was too small.
  private def device_dump : String
    dump { |buffer, capacity| LibDistoBle.devices_dump(buffer, capacity) }
  end

  private def services_dump(channel : Void*) : String
    dump { |buffer, capacity| LibDistoBle.services_dump(channel, buffer, capacity) }
  end

  private def dump(& : UInt8*, LibC::SizeT -> LibC::SizeT) : String
    capacity = 64 * 1024

    loop do
      buffer = Bytes.new(capacity)
      needed = yield buffer.to_unsafe, capacity.to_u64
      if needed > capacity
        capacity = needed.to_i
        next if capacity <= 8 * 1024 * 1024
      end
      return needed > 0 ? String.new(buffer[0, needed.to_i]) : ""
    end
  end

  private def check(status : Int32, context : String) : Nil
    return if status == LibDistoBle::STATUS_OK
    message = LibDistoBle.last_error_message
    text = message.null? ? "" : String.new(message)
    raise Error.new("#{context}: #{text} (status #{status})")
  end
end
