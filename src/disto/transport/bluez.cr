require "process"
require "../dbus"
require "../protocol"
require "../transport"

# Linux BLE transport backed by BlueZ over D-Bus.
#
# BlueZ exposes each remote GATT characteristic as a `GattCharacteristic1`
# object. Values arrive as `PropertiesChanged` signals, so the reader is a
# small message pump rather than a socket.
class Disto::Transport::BlueZ < Disto::Transport
  BLUEZ              = "org.bluez"
  ADAPTER_IFACE      = "org.bluez.Adapter1"
  DEVICE_IFACE       = "org.bluez.Device1"
  GATT_SERVICE_IFACE = "org.bluez.GattService1"
  GATT_CHAR_IFACE    = "org.bluez.GattCharacteristic1"
  OBJECT_MANAGER     = "org.freedesktop.DBus.ObjectManager"
  PROPS_IFACE        = "org.freedesktop.DBus.Properties"
  SIGNAL_MATCH       = "type='signal',sender='org.bluez',interface='org.freedesktop.DBus.Properties',member='PropertiesChanged'"

  getter adapter_path : String?

  @conn : DBus::Connection
  @device_path : String?
  @char_by_uuid = {} of String => String
  @char_by_path = {} of String => String

  def initialize
    @conn = DBus::Connection.open_system
    @conn.add_match(SIGNAL_MATCH)
  end

  def scan(duration : Time::Span, name_prefix : String = "DISTO") : Array(Device)
    adapter = adapter_path || find_adapter
    @adapter_path = adapter

    start_discovery(adapter)

    found = {} of String => Device
    deadline = Time.instant + duration
    loop do
      collect_devices(found, name_prefix)
      break if !name_prefix.empty? && !found.empty?
      break if Time.instant >= deadline
      sleep 0.25.seconds
    end
    collect_devices(found, name_prefix)
    stop_discovery(adapter)
    found.values
  end

  def connect(address : String, timeout : Time::Span = 30.seconds) : Nil
    adapter = adapter_path || find_adapter
    @adapter_path = adapter
    path = device_path(adapter, address)
    connect_device(adapter, path, address, timeout)

    @device_path = path
    unless wait_for_characteristics(path, timeout)
      raise DBus::Error.new("connected to #{address} but found no DISTO GATT characteristics")
    end
  end

  def disconnect : Nil
    if path = @device_path
      begin
        @conn.call(BLUEZ, path, DEVICE_IFACE, "Disconnect")
      rescue DBus::Error
      end
    end
    @device_path = nil
    @char_by_uuid.clear
    @char_by_path.clear
  end

  def connected? : Bool
    path = @device_path
    return false unless path
    interfaces = objects[path]?
    return false unless interfaces
    props = interfaces[DEVICE_IFACE]?
    return false unless props
    DBus.as_bool(DBus.get(props, "Connected")) == true
  rescue DBus::Error
    false
  end

  def bonded?(address : String) : Bool
    adapter = adapter_path || find_adapter
    path = device_path(adapter, address)
    interfaces = objects[path]?
    return false unless interfaces
    props = interfaces[DEVICE_IFACE]?
    return false unless props
    DBus.as_bool(DBus.get(props, "Paired")) == true
  rescue DBus::Error
    false
  end

  # BlueZ has no client-only Pair API without registering an agent; delegate
  # the one-time bond to bluetoothctl, which ships with BlueZ.
  def pair(address : String) : Bool
    output = IO::Memory.new
    status = Process.run("bluetoothctl", ["pair", address], output: output, error: output)
    status.success?
  rescue
    false
  end

  def trust(address : String) : Nil
    set_trusted(address, true)
  end

  # Disconnect and clear BlueZ's trusted flag, which is what makes bluetoothd
  # reconnect to the device on its own.
  def release(address : String) : Nil
    disconnect
    set_trusted(address, false)
  end

  private def set_trusted(address : String, trusted : Bool) : Nil
    adapter = adapter_path || find_adapter
    @adapter_path = adapter
    path = device_path(adapter, address)
    @conn.call(BLUEZ, path, PROPS_IFACE, "Set") do |iter|
      DBus::Encode.string(iter, DEVICE_IFACE)
      DBus::Encode.string(iter, "Trusted")
      DBus::Encode.variant_bool(iter, trusted)
    end
  rescue DBus::Error
    # Trusting is an optimization; a failure must not block the connection.
  end

  def subscribe(uuid : String) : Nil
    @conn.call(BLUEZ, characteristic_path(uuid), GATT_CHAR_IFACE, "StartNotify")
  end

  def write(uuid : String, data : Bytes) : Nil
    @conn.call(BLUEZ, characteristic_path(uuid), GATT_CHAR_IFACE, "WriteValue", 15_000) do |iter|
      DBus::Encode.byte_array(iter, data)
      DBus::Encode.empty_options(iter)
    end
  end

  def read(uuid : String, timeout : Time::Span = 7.5.seconds) : Bytes?
    msg = @conn.call(BLUEZ, characteristic_path(uuid), GATT_CHAR_IFACE, "ReadValue",
      timeout.total_milliseconds.to_i) do |iter|
      DBus::Encode.empty_options(iter)
    end
    DBus.as_bytes(msg.body.first?)
  end

  # Poll the D-Bus queue without blocking the Crystal scheduler, so other
  # fibers (discovery, commands) keep running.
  def receive(timeout : Time::Span = 1.second) : Notification?
    deadline = Time.instant + timeout
    loop do
      if msg = @conn.next_message(0)
        if notification = notification_from(msg)
          return notification
        end
      elsif Time.instant >= deadline
        return nil
      else
        sleep 10.milliseconds
      end
    end
  end

  def close : Nil
    disconnect
    @conn.close
  end

  # Connect to any device and return its GATT tree as service UUID ->
  # characteristic UUIDs. Useful for identifying a DISTO that advertises no
  # name, and for seeing exactly which characteristics a model exposes.
  def probe(address : String, timeout : Time::Span = 20.seconds) : Array(Tuple(String, Array(String)))
    adapter = adapter_path || find_adapter
    @adapter_path = adapter
    path = device_path(adapter, address)
    connect_device(adapter, path, address, timeout)
    @device_path = path
    wait_for_services(path, timeout)
    gatt_tree(path)
  end

  private def connect_device(adapter : String, path : String, address : String, timeout : Time::Span) : Nil
    # A bonded device is usually still in BlueZ's cache. Try it directly first
    # so we do not RemoveDevice and risk dropping the bond.
    if device_known?(path)
      begin
        @conn.call(BLUEZ, path, DEVICE_IFACE, "Connect", timeout.total_milliseconds.to_i)
        return
      rescue e : DBus::Error
        raise e if e.message.try(&.includes?("AlreadyConnected"))
        # Fall through to a fresh discovery below.
      end
    end

    fresh_discover(adapter, path, address, timeout > 12.seconds ? 12.seconds : timeout)
    @conn.call(BLUEZ, path, DEVICE_IFACE, "Connect", timeout.total_milliseconds.to_i)
  rescue e : DBus::Error
    raise e if e.message.try(&.includes?("AlreadyConnected"))
    raise e if e.message.try(&.includes?("not advertising"))
    fresh_discover(adapter, path, address, timeout > 12.seconds ? 12.seconds : timeout)
    @conn.call(BLUEZ, path, DEVICE_IFACE, "Connect", timeout.total_milliseconds.to_i)
  end

  private def device_known?(path : String) : Bool
    objects.has_key?(path)
  end

  private def fresh_discover(adapter : String, path : String, address : String, timeout : Time::Span) : Nil
    begin
      @conn.call(BLUEZ, adapter, ADAPTER_IFACE, "RemoveDevice") do |iter|
        DBus::Encode.object_path(iter, path)
      end
    rescue DBus::Error
    end

    start_discovery(adapter)

    deadline = Time.instant + timeout
    found = false
    while Time.instant < deadline
      if objects.has_key?(path)
        found = true
        break
      end
      sleep 0.25.seconds
    end
    stop_discovery(adapter)

    return if found
    raise DBus::Error.new(
      "device #{address} is not advertising. Wake the DISTO (press a key so its " \
      "display is on), disconnect it from any phone/tablet app, and retry."
    )
  end

  private def device_connected?(path : String) : Bool
    interfaces = objects[path]?
    return false unless interfaces
    props = interfaces[DEVICE_IFACE]?
    return false unless props
    DBus.as_bool(DBus.get(props, "Connected")) == true
  end

  private def wait_for_services(device : String, timeout : Time::Span) : Nil
    deadline = Time.instant + timeout
    loop do
      return if services_resolved?(device)
      break if Time.instant >= deadline
      sleep 0.2.seconds
    end
  end

  private def services_resolved?(device : String) : Bool
    interfaces = objects[device]?
    return false unless interfaces
    props = interfaces[DEVICE_IFACE]?
    return false unless props
    DBus.as_bool(DBus.get(props, "ServicesResolved")) == true
  end

  # Power the adapter if needed and start LE discovery. Setting the filter
  # explicitly means we do not depend on whatever filter another client left
  # behind.
  private def start_discovery(adapter : String) : Nil
    ensure_adapter_powered(adapter)
    begin
      @conn.call(BLUEZ, adapter, ADAPTER_IFACE, "SetDiscoveryFilter") do |iter|
        DBus::Encode.string_variant_dict(iter, [{"Transport", "le"}])
      end
    rescue DBus::Error
    end
    begin
      @conn.call(BLUEZ, adapter, ADAPTER_IFACE, "StartDiscovery")
    rescue DBus::Error
      # Already discovering is fine.
    end
  end

  private def ensure_adapter_powered(adapter : String) : Nil
    interfaces = objects[adapter]?
    return unless interfaces
    props = interfaces[ADAPTER_IFACE]?
    return unless props
    return if DBus.as_bool(DBus.get(props, "Powered")) == true

    @conn.call(BLUEZ, adapter, PROPS_IFACE, "Set") do |iter|
      DBus::Encode.string(iter, ADAPTER_IFACE)
      DBus::Encode.string(iter, "Powered")
      DBus::Encode.variant_bool(iter, true)
    end
    sleep 0.5.seconds
  rescue DBus::Error
  end

  private def find_adapter : String
    objects.each do |path, interfaces|
      return path if interfaces.has_key?(ADAPTER_IFACE)
    end
    raise DBus::Error.new("no Bluetooth adapter found (is bluetoothd running?)")
  end

  private def stop_discovery(adapter : String) : Nil
    @conn.call(BLUEZ, adapter, ADAPTER_IFACE, "StopDiscovery")
  rescue DBus::Error
  end

  private def objects : Hash(String, Hash(String, DBus::Value))
    msg = @conn.call(BLUEZ, "/", OBJECT_MANAGER, "GetManagedObjects")
    result = {} of String => Hash(String, DBus::Value)
    top = msg.body.first?
    return result unless top.is_a?(DBus::DictValue)

    top.entries.each do |(path_value, interfaces_value)|
      path = DBus.as_string(path_value)
      next unless path
      interfaces = {} of String => DBus::Value
      if interfaces_value.is_a?(DBus::DictValue)
        interfaces_value.entries.each do |(name_value, props)|
          name = DBus.as_string(name_value)
          interfaces[name] = props if name
        end
      end
      result[path] = interfaces
    end
    result
  end

  private def collect_devices(found : Hash(String, Device), name_prefix : String) : Nil
    adapter = @adapter_path
    return unless adapter

    objects.each do |path, interfaces|
      next unless path.starts_with?("#{adapter}/dev_")
      props = interfaces[DEVICE_IFACE]?
      next unless props

      address = DBus.as_string(DBus.get(props, "Address"))
      next unless address

      name = DBus.as_string(DBus.get(props, "Name")) || DBus.as_string(DBus.get(props, "Alias"))
      rssi = DBus.as_i16(DBus.get(props, "RSSI"))
      services = DBus.as_strings(DBus.get(props, "UUIDs"))

      if name_prefix.empty? || name_matches?(name, name_prefix) ||
         name_matches?(name, "LEICA") || advertises_disto?(services)
        found[address] = Device.new(address, name, rssi, services)
      end
    end
  end

  private def name_matches?(name : String?, prefix : String) : Bool
    return false unless name
    name.upcase.includes?(prefix.upcase)
  end

  private def advertises_disto?(services : Array(String)) : Bool
    services.any? { |uuid| uuid.downcase == Protocol::SERVICE }
  end

  private def device_path(adapter : String, address : String) : String
    "#{adapter}/dev_#{address.upcase.gsub(':', '_')}"
  end

  private def wait_for_characteristics(device : String, timeout : Time::Span) : Bool
    deadline = Time.instant + timeout
    loop do
      return true if services_resolved?(device) && refresh_characteristics(device)
      break if Time.instant >= deadline
      sleep 0.2.seconds
    end
    false
  end

  private def refresh_characteristics(device : String) : Bool
    @char_by_uuid.clear
    @char_by_path.clear
    objects.each do |path, interfaces|
      next unless path.starts_with?(device)
      props = interfaces[GATT_CHAR_IFACE]?
      next unless props

      uuid = DBus.as_string(DBus.get(props, "UUID"))
      next unless uuid
      uuid = uuid.downcase
      next unless Protocol::Characteristic.from_uuid?(uuid)

      @char_by_uuid[uuid] = path
      @char_by_path[path] = uuid
    end
    !@char_by_uuid.empty?
  end

  private def gatt_tree(device : String) : Array(Tuple(String, Array(String)))
    service_by_path = {} of String => String
    objects.each do |path, interfaces|
      next unless path.starts_with?(device)
      props = interfaces[GATT_SERVICE_IFACE]?
      next unless props
      uuid = DBus.as_string(DBus.get(props, "UUID"))
      service_by_path[path] = uuid.downcase if uuid
    end

    tree = {} of String => Array(String)
    service_by_path.each { |_, uuid| tree[uuid] = [] of String }
    objects.each do |path, interfaces|
      next unless path.starts_with?(device)
      props = interfaces[GATT_CHAR_IFACE]?
      next unless props
      uuid = DBus.as_string(DBus.get(props, "UUID"))
      next unless uuid
      flags = DBus.as_strings(DBus.get(props, "Flags"))
      label = flags.empty? ? uuid.downcase : "#{uuid.downcase} [#{flags.join(", ")}]"
      slash = path.rindex('/')
      parent = slash ? path[0, slash] : path
      service = service_by_path[parent]?
      tree[service] << label if service
    end
    tree.to_a
  end

  private def characteristic_path(uuid : String) : String
    @char_by_uuid[uuid.downcase]? ||
      raise DBus::Error.new("characteristic #{uuid} not found (not connected?)")
  end

  private def notification_from(msg : DBus::Message) : Notification?
    return nil unless msg.signal?(PROPS_IFACE, "PropertiesChanged")
    return nil unless DBus.as_string(msg.body[0]?) == GATT_CHAR_IFACE

    path = msg.path
    return nil unless path
    uuid = @char_by_path[path]?
    return nil unless uuid

    changed = msg.body[1]?
    return nil unless changed
    bytes = DBus.as_bytes(DBus.get(changed, "Value"))
    return nil unless bytes
    Notification.new(uuid, bytes)
  end
end
