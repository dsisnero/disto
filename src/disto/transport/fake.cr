require "../transport"

# In-memory transport for tests and for developing against captured traffic.
class Disto::Transport::Fake < Disto::Transport
  getter written = [] of Tuple(String, Bytes)
  getter subscribed = [] of String
  getter connected_address : String?
  getter released = [] of String
  property scan_result = [] of Device
  property read_values = {} of String => Bytes

  @queue = Deque(Notification).new

  def push(characteristic : String, value : Bytes) : Nil
    @queue << Notification.new(characteristic, value)
  end

  def push_measurement(value : Bytes) : Nil
    push(Protocol::BASIC_MEASUREMENT_VALUES, value)
  end

  def scan(duration : Time::Span, name_prefix : String = "DISTO") : Array(Device)
    @scan_result
  end

  def connect(address : String, timeout : Time::Span = 30.seconds) : Nil
    @connected_address = address
  end

  def disconnect : Nil
    @connected_address = nil
  end

  def connected? : Bool
    !@connected_address.nil?
  end

  def subscribe(uuid : String) : Nil
    @subscribed << uuid.downcase
  end

  def write(uuid : String, data : Bytes) : Nil
    @written << {uuid.downcase, data}
  end

  def read(uuid : String, timeout : Time::Span = 7.5.seconds) : Bytes?
    @read_values[uuid.downcase]?
  end

  def receive(timeout : Time::Span = 1.second) : Notification?
    @queue.shift?
  end

  def release(address : String) : Nil
    @released << address
    disconnect
  end

  def close : Nil
    disconnect
  end
end
