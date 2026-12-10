# Minimal libdbus 1.x binding, just enough for the BlueZ GATT client.
#
# This is intentionally small and MIT licensed; it links the runtime
# `libdbus-1.so.3` directly so the `-dev` package is not required to build.
@[Link(ldflags: "-l:libdbus-1.so.3")]
lib LibDBus
  alias DBusConnection = Void*
  alias DBusMessage = Void*

  BUS_SESSION = 0
  BUS_SYSTEM  = 1

  TYPE_INVALID     =   0
  TYPE_BYTE        = 121
  TYPE_BOOLEAN     =  98
  TYPE_INT16       = 110
  TYPE_UINT16      = 113
  TYPE_INT32       = 105
  TYPE_UINT32      = 117
  TYPE_INT64       = 120
  TYPE_UINT64      = 116
  TYPE_DOUBLE      = 100
  TYPE_STRING      = 115
  TYPE_OBJECT_PATH = 111
  TYPE_SIGNATURE   = 103
  TYPE_ARRAY       =  97
  TYPE_VARIANT     = 118
  TYPE_STRUCT      = 114
  TYPE_DICT_ENTRY  = 101
  TYPE_UNIX_FD     = 104

  MESSAGE_TYPE_METHOD_CALL   = 1
  MESSAGE_TYPE_METHOD_RETURN = 2
  MESSAGE_TYPE_ERROR         = 3
  MESSAGE_TYPE_SIGNAL        = 4

  # Opaque by design: libdbus passes this struct by pointer only.
  struct DBusMessageIter
    data : StaticArray(UInt64, 9)
  end

  struct DBusError
    name : UInt8*
    message : UInt8*
    dummy : UInt32
    padding1 : Void*
  end

  fun threads_init_default = dbus_threads_init_default : Int32
  fun error_init = dbus_error_init(error : DBusError*) : Void
  fun error_is_set = dbus_error_is_set(error : DBusError*) : Int32
  fun error_free = dbus_error_free(error : DBusError*) : Void

  fun bus_get = dbus_bus_get(bus : Int32, error : DBusError*) : DBusConnection
  fun bus_add_match = dbus_bus_add_match(conn : DBusConnection, rule : UInt8*, error : DBusError*) : Int32
  fun connection_flush = dbus_connection_flush(conn : DBusConnection) : Void
  fun connection_unref = dbus_connection_unref(conn : DBusConnection) : Void
  fun connection_read_write = dbus_connection_read_write(conn : DBusConnection, timeout_ms : Int32) : Int32
  fun connection_pop_message = dbus_connection_pop_message(conn : DBusConnection) : DBusMessage

  fun connection_send_with_reply_and_block = dbus_connection_send_with_reply_and_block(
    conn : DBusConnection, message : DBusMessage, timeout_ms : Int32, error : DBusError*,
  ) : DBusMessage
  fun message_new_method_call = dbus_message_new_method_call(
    destination : UInt8*, path : UInt8*, interface : UInt8*, method : UInt8*,
  ) : DBusMessage
  fun message_unref = dbus_message_unref(message : DBusMessage) : Void
  fun message_get_type = dbus_message_get_type(message : DBusMessage) : Int32
  fun message_get_path = dbus_message_get_path(message : DBusMessage) : UInt8*
  fun message_get_interface = dbus_message_get_interface(message : DBusMessage) : UInt8*
  fun message_get_member = dbus_message_get_member(message : DBusMessage) : UInt8*
  fun message_get_sender = dbus_message_get_sender(message : DBusMessage) : UInt8*

  fun message_iter_init_append = dbus_message_iter_init_append(message : DBusMessage, iter : DBusMessageIter*) : Int32
  fun message_iter_append_basic = dbus_message_iter_append_basic(iter : DBusMessageIter*, type : Int32, value : Void*) : Int32
  fun message_iter_open_container = dbus_message_iter_open_container(
    iter : DBusMessageIter*, type : Int32, contained_signature : UInt8*, sub : DBusMessageIter*,
  ) : Int32
  fun message_iter_close_container = dbus_message_iter_close_container(iter : DBusMessageIter*, sub : DBusMessageIter*) : Int32
  fun message_iter_init = dbus_message_iter_init(message : DBusMessage, iter : DBusMessageIter*) : Int32
  fun message_iter_get_arg_type = dbus_message_iter_get_arg_type(iter : DBusMessageIter*) : Int32
  fun message_iter_get_basic = dbus_message_iter_get_basic(iter : DBusMessageIter*, value : Void*) : Void
  fun message_iter_recurse = dbus_message_iter_recurse(iter : DBusMessageIter*, sub : DBusMessageIter*) : Void
  fun message_iter_next = dbus_message_iter_next(iter : DBusMessageIter*) : Int32
end

module Disto::DBus
  class Error < Exception
  end

  # Decoded D-Bus value tree.
  abstract class Value
  end

  class StrValue < Value
    getter value : String

    def initialize(@value : String)
    end
  end

  class PathValue < Value
    getter value : String

    def initialize(@value : String)
    end
  end

  class SigValue < Value
    getter value : String

    def initialize(@value : String)
    end
  end

  class BoolValue < Value
    getter? value : Bool

    def initialize(@value : Bool)
    end
  end

  class ByteValue < Value
    getter value : UInt8

    def initialize(@value : UInt8)
    end
  end

  class U16Value < Value
    getter value : UInt16

    def initialize(@value : UInt16)
    end
  end

  class I16Value < Value
    getter value : Int16

    def initialize(@value : Int16)
    end
  end

  class U32Value < Value
    getter value : UInt32

    def initialize(@value : UInt32)
    end
  end

  class I32Value < Value
    getter value : Int32

    def initialize(@value : Int32)
    end
  end

  class U64Value < Value
    getter value : UInt64

    def initialize(@value : UInt64)
    end
  end

  class I64Value < Value
    getter value : Int64

    def initialize(@value : Int64)
    end
  end

  class DoubleValue < Value
    getter value : Float64

    def initialize(@value : Float64)
    end
  end

  class ArrayValue < Value
    getter items : Array(Value)

    def initialize(@items : Array(Value))
    end
  end

  class StructValue < Value
    getter items : Array(Value)

    def initialize(@items : Array(Value))
    end
  end

  class DictValue < Value
    getter entries : Array(Tuple(Value, Value))

    def initialize(@entries : Array(Tuple(Value, Value)))
    end
  end

  class VariantValue < Value
    getter value : Value

    def initialize(@value : Value)
    end
  end

  # One received message, already decoded.
  class Message
    getter type : Int32
    getter path : String?
    getter interface : String?
    getter member : String?
    getter sender : String?
    getter body : Array(Value)

    def initialize(@type, @path, @interface, @member, @sender, @body)
    end

    def signal?(iface : String, name : String) : Bool
      @type == LibDBus::MESSAGE_TYPE_SIGNAL && @interface == iface && @member == name
    end
  end

  # Look up a string property in a decoded `a{sv}` dictionary.
  def self.get(value : Value, key : String) : Value?
    value = value.as(VariantValue).value if value.is_a?(VariantValue)
    return nil unless value.is_a?(DictValue)
    value.entries.each do |(k, v)|
      next unless k.is_a?(StrValue)
      next unless k.value == key
      return v.value if v.is_a?(VariantValue)
      return v
    end
    nil
  end

  def self.as_string(value : Value?) : String?
    case value
    when StrValue, PathValue, SigValue
      value.value
    when VariantValue
      as_string(value.value)
    end
  end

  def self.as_bool(value : Value?) : Bool?
    case value
    when BoolValue    then value.value?
    when VariantValue then as_bool(value.value)
    end
  end

  def self.as_i16(value : Value?) : Int16?
    case value
    when I16Value     then value.value
    when I32Value     then value.value.to_i16
    when VariantValue then as_i16(value.value)
    end
  end

  def self.as_strings(value : Value?) : Array(String)
    value = value.value if value.is_a?(VariantValue)
    return [] of String unless value.is_a?(ArrayValue)
    value.items.compact_map { |item| as_string(item) }
  end

  def self.as_bytes(value : Value?) : Bytes?
    value = value.value if value.is_a?(VariantValue)
    return nil unless value.is_a?(ArrayValue)
    Bytes.new(value.items.size) do |i|
      item = value.items[i]
      item.is_a?(ByteValue) ? item.value : 0_u8
    end
  end

  def self.error_text(err : LibDBus::DBusError*) : String
    return "D-Bus error" unless LibDBus.error_is_set(err) != 0
    name = err.value.name.null? ? "unknown" : String.new(err.value.name)
    message = err.value.message.null? ? "" : String.new(err.value.message)
    LibDBus.error_free(err)
    "#{name}: #{message}"
  end

  class Connection
    getter raw : LibDBus::DBusConnection

    def initialize(@raw : LibDBus::DBusConnection)
    end

    def self.open(bus : Int32 = LibDBus::BUS_SYSTEM) : Connection
      LibDBus.threads_init_default
      err = LibDBus::DBusError.new
      LibDBus.error_init(pointerof(err))
      conn = LibDBus.bus_get(bus, pointerof(err))
      if conn.null?
        raise Error.new(Disto::DBus.error_text(pointerof(err)))
      end
      new(conn)
    end

    def self.open_system : Connection
      open(LibDBus::BUS_SYSTEM)
    end

    def close : Nil
      LibDBus.connection_unref(@raw) unless @raw.null?
    end

    def add_match(rule : String) : Nil
      err = LibDBus::DBusError.new
      LibDBus.error_init(pointerof(err))
      LibDBus.bus_add_match(@raw, rule, pointerof(err))
      if LibDBus.error_is_set(pointerof(err)) != 0
        raise Error.new(Disto::DBus.error_text(pointerof(err)))
      end
      LibDBus.connection_flush(@raw)
    end

    # Call a method and decode the reply. The block appends the body, if any.
    def call(destination : String, path : String, interface : String,
             member : String, timeout_ms : Int32 = 5000,
             & : LibDBus::DBusMessageIter* ->) : Message
      msg = LibDBus.message_new_method_call(destination, path, interface, member)
      raise Error.new("could not allocate D-Bus message") if msg.null?
      iter = LibDBus::DBusMessageIter.new
      LibDBus.message_iter_init_append(msg, pointerof(iter))
      yield pointerof(iter)

      err = LibDBus::DBusError.new
      LibDBus.error_init(pointerof(err))
      reply = LibDBus.connection_send_with_reply_and_block(@raw, msg, timeout_ms, pointerof(err))
      LibDBus.message_unref(msg)
      if reply.null?
        raise Error.new(Disto::DBus.error_text(pointerof(err)))
      end
      decode_message(reply)
    end

    def call(destination : String, path : String, interface : String,
             member : String, timeout_ms : Int32 = 5000) : Message
      call(destination, path, interface, member, timeout_ms) do |_|
      end
    end

    # Wait up to `timeout_ms` for traffic and return one message, or nil.
    def next_message(timeout_ms : Int32 = 100) : Message?
      LibDBus.connection_read_write(@raw, timeout_ms)
      loop do
        raw = LibDBus.connection_pop_message(@raw)
        return nil if raw.null?
        msg = decode_message(raw)
        return msg if msg
      end
    end

    private def decode_message(raw : LibDBus::DBusMessage) : Message
      type = LibDBus.message_get_type(raw)
      path = string_or_nil(LibDBus.message_get_path(raw))
      iface = string_or_nil(LibDBus.message_get_interface(raw))
      member = string_or_nil(LibDBus.message_get_member(raw))
      sender = string_or_nil(LibDBus.message_get_sender(raw))
      body = decode_body(raw)
      LibDBus.message_unref(raw)
      Message.new(type, path, iface, member, sender, body)
    end

    private def decode_body(raw : LibDBus::DBusMessage) : Array(Value)
      iter = LibDBus::DBusMessageIter.new
      return [] of Value if LibDBus.message_iter_init(raw, pointerof(iter)) == 0
      values = [] of Value
      loop do
        break if LibDBus.message_iter_get_arg_type(pointerof(iter)) == LibDBus::TYPE_INVALID
        values << self.class.decode_iter(pointerof(iter))
        break if LibDBus.message_iter_next(pointerof(iter)) == 0
      end
      values
    end

    protected def self.decode_iter(iter : LibDBus::DBusMessageIter*) : Value
      case LibDBus.message_iter_get_arg_type(iter)
      when LibDBus::TYPE_STRING      then StrValue.new(read_string(iter))
      when LibDBus::TYPE_OBJECT_PATH then PathValue.new(read_string(iter))
      when LibDBus::TYPE_SIGNATURE   then SigValue.new(read_string(iter))
      when LibDBus::TYPE_BOOLEAN     then BoolValue.new(read_bool(iter))
      when LibDBus::TYPE_BYTE        then ByteValue.new(read_u8(iter))
      when LibDBus::TYPE_UINT16      then U16Value.new(read_u16(iter))
      when LibDBus::TYPE_INT16       then I16Value.new(read_i16(iter))
      when LibDBus::TYPE_UINT32      then U32Value.new(read_u32(iter))
      when LibDBus::TYPE_INT32       then I32Value.new(read_i32(iter))
      when LibDBus::TYPE_UINT64      then U64Value.new(read_u64(iter))
      when LibDBus::TYPE_INT64       then I64Value.new(read_i64(iter))
      when LibDBus::TYPE_DOUBLE      then DoubleValue.new(read_double(iter))
      when LibDBus::TYPE_ARRAY
        items = read_children(iter)
        if !items.empty? && items.all?(DictValue)
          DictValue.new(items.flat_map { |item| item.as(DictValue).entries })
        else
          ArrayValue.new(items)
        end
      when LibDBus::TYPE_STRUCT
        StructValue.new(read_children(iter))
      when LibDBus::TYPE_DICT_ENTRY
        sub = LibDBus::DBusMessageIter.new
        LibDBus.message_iter_recurse(iter, pointerof(sub))
        key = decode_iter(pointerof(sub))
        LibDBus.message_iter_next(pointerof(sub))
        value = decode_iter(pointerof(sub))
        entry = [] of Tuple(Value, Value)
        entry << {key, value}
        DictValue.new(entry)
      when LibDBus::TYPE_VARIANT
        sub = LibDBus::DBusMessageIter.new
        LibDBus.message_iter_recurse(iter, pointerof(sub))
        VariantValue.new(decode_iter(pointerof(sub)))
      else
        # Unsupported basic type; skip it rather than crash the reader.
        StrValue.new("")
      end
    end

    protected def self.read_children(iter : LibDBus::DBusMessageIter*) : Array(Value)
      sub = LibDBus::DBusMessageIter.new
      LibDBus.message_iter_recurse(iter, pointerof(sub))
      items = [] of Value
      loop do
        break if LibDBus.message_iter_get_arg_type(pointerof(sub)) == LibDBus::TYPE_INVALID
        items << decode_iter(pointerof(sub))
        break if LibDBus.message_iter_next(pointerof(sub)) == 0
      end
      items
    end

    protected def self.read_string(iter : LibDBus::DBusMessageIter*) : String
      ptr = Pointer(UInt8).null
      LibDBus.message_iter_get_basic(iter, pointerof(ptr).as(Void*))
      ptr.null? ? "" : String.new(ptr)
    end

    protected def self.read_bool(iter) : Bool
      v = 0_i32
      LibDBus.message_iter_get_basic(iter, pointerof(v).as(Void*))
      v != 0
    end

    protected def self.read_u8(iter) : UInt8
      v = 0_u8
      LibDBus.message_iter_get_basic(iter, pointerof(v).as(Void*))
      v
    end

    protected def self.read_u16(iter) : UInt16
      v = 0_u16
      LibDBus.message_iter_get_basic(iter, pointerof(v).as(Void*))
      v
    end

    protected def self.read_i16(iter) : Int16
      v = 0_i16
      LibDBus.message_iter_get_basic(iter, pointerof(v).as(Void*))
      v
    end

    protected def self.read_u32(iter) : UInt32
      v = 0_u32
      LibDBus.message_iter_get_basic(iter, pointerof(v).as(Void*))
      v
    end

    protected def self.read_i32(iter) : Int32
      v = 0_i32
      LibDBus.message_iter_get_basic(iter, pointerof(v).as(Void*))
      v
    end

    protected def self.read_u64(iter) : UInt64
      v = 0_u64
      LibDBus.message_iter_get_basic(iter, pointerof(v).as(Void*))
      v
    end

    protected def self.read_i64(iter) : Int64
      v = 0_i64
      LibDBus.message_iter_get_basic(iter, pointerof(v).as(Void*))
      v
    end

    protected def self.read_double(iter) : Float64
      v = 0.0
      LibDBus.message_iter_get_basic(iter, pointerof(v).as(Void*))
      v
    end

    private def string_or_nil(ptr : UInt8*) : String?
      ptr.null? ? nil : String.new(ptr)
    end
  end

  # Encoding helpers for method-call bodies.
  module Encode
    def self.string(iter : LibDBus::DBusMessageIter*, value : String) : Nil
      s = value.to_unsafe
      LibDBus.message_iter_append_basic(iter, LibDBus::TYPE_STRING, pointerof(s).as(Void*))
    end

    def self.object_path(iter : LibDBus::DBusMessageIter*, value : String) : Nil
      s = value.to_unsafe
      LibDBus.message_iter_append_basic(iter, LibDBus::TYPE_OBJECT_PATH, pointerof(s).as(Void*))
    end

    def self.byte_array(iter : LibDBus::DBusMessageIter*, bytes : Bytes) : Nil
      sub = LibDBus::DBusMessageIter.new
      LibDBus.message_iter_open_container(iter, LibDBus::TYPE_ARRAY, "y", pointerof(sub))
      bytes.each do |byte|
        v = byte
        LibDBus.message_iter_append_basic(pointerof(sub), LibDBus::TYPE_BYTE, pointerof(v).as(Void*))
      end
      LibDBus.message_iter_close_container(iter, pointerof(sub))
    end

    # An empty `a{sv}` dictionary, the options argument BlueZ methods take.
    def self.empty_options(iter : LibDBus::DBusMessageIter*) : Nil
      sub = LibDBus::DBusMessageIter.new
      LibDBus.message_iter_open_container(iter, LibDBus::TYPE_ARRAY, "{sv}", pointerof(sub))
      LibDBus.message_iter_close_container(iter, pointerof(sub))
    end

    # A boolean wrapped in a variant, for `Properties.Set`.
    def self.variant_bool(iter : LibDBus::DBusMessageIter*, value : Bool) : Nil
      sub = LibDBus::DBusMessageIter.new
      LibDBus.message_iter_open_container(iter, LibDBus::TYPE_VARIANT, "b", pointerof(sub))
      raw = value ? 1_i32 : 0_i32
      LibDBus.message_iter_append_basic(pointerof(sub), LibDBus::TYPE_BOOLEAN, pointerof(raw).as(Void*))
      LibDBus.message_iter_close_container(iter, pointerof(sub))
    end

    # A string wrapped in a variant.
    def self.variant_string(iter : LibDBus::DBusMessageIter*, value : String) : Nil
      sub = LibDBus::DBusMessageIter.new
      LibDBus.message_iter_open_container(iter, LibDBus::TYPE_VARIANT, "s", pointerof(sub))
      s = value.to_unsafe
      LibDBus.message_iter_append_basic(pointerof(sub), LibDBus::TYPE_STRING, pointerof(s).as(Void*))
      LibDBus.message_iter_close_container(iter, pointerof(sub))
    end

    # A string -> string variant dictionary (`a{sv}`), used by
    # `Adapter1.SetDiscoveryFilter`.
    def self.string_variant_dict(iter : LibDBus::DBusMessageIter*, pairs : Array(Tuple(String, String))) : Nil
      sub = LibDBus::DBusMessageIter.new
      LibDBus.message_iter_open_container(iter, LibDBus::TYPE_ARRAY, "{sv}", pointerof(sub))
      pairs.each do |(key, value)|
        entry = LibDBus::DBusMessageIter.new
        LibDBus.message_iter_open_container(pointerof(sub), LibDBus::TYPE_DICT_ENTRY, Pointer(UInt8).null, pointerof(entry))
        string(pointerof(entry), key)
        variant_string(pointerof(entry), value)
        LibDBus.message_iter_close_container(pointerof(sub), pointerof(entry))
      end
      LibDBus.message_iter_close_container(iter, pointerof(sub))
    end
  end
end
