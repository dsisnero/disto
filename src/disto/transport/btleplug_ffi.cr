# Crystal bindings for the `disto_ble` C ABI (`native/disto_ble`).
#
# The library is built with `make native`; link flags come from the Makefile
# (`make build-btleplug`), which also sets the runtime search path.
@[Link("disto_ble")]
lib LibDistoBle
  ABI_VERSION = 1

  STATUS_OK           =   0
  STATUS_ERROR_ARG    =  -2
  STATUS_TIMEOUT      =  -4
  STATUS_DISCONNECTED =  -5
  STATUS_TOO_SMALL    =  -6
  STATUS_IO           =  -9
  STATUS_NOT_FOUND    = -10

  fun abi_version = disto_ble_abi_version : UInt32
  fun last_error_message = disto_ble_last_error_message : UInt8*

  fun scan_start = disto_ble_scan_start : Int32
  fun scan_stop = disto_ble_scan_stop : Int32
  fun devices_dump = disto_ble_devices_dump(buffer : UInt8*, cap : LibC::SizeT) : LibC::SizeT

  fun connect = disto_ble_connect(device_id : UInt8*, timeout_ms : UInt32,
                                  out_channel : Void**) : Int32

  fun subscribe = disto_ble_subscribe(channel : Void*, characteristic_uuid : UInt8*) : Int32
  fun write = disto_ble_write(channel : Void*, characteristic_uuid : UInt8*,
                              with_response : Int32, data : UInt8*,
                              len : LibC::SizeT) : Int32
  fun read = disto_ble_read(channel : Void*, characteristic_uuid : UInt8*,
                            buffer : UInt8*, cap : LibC::SizeT, timeout_ms : UInt32,
                            out_len : LibC::SizeT*) : Int32
  fun next_notification = disto_ble_next_notification(
    channel : Void*,
    buffer : UInt8*, cap : LibC::SizeT,
    uuid_buffer : UInt8*, uuid_cap : LibC::SizeT,
    timeout_ms : UInt32, out_len : LibC::SizeT*,
  ) : Int32
  fun services_dump = disto_ble_services_dump(channel : Void*, buffer : UInt8*,
                                              cap : LibC::SizeT) : LibC::SizeT

  fun is_connected = disto_ble_is_connected(channel : Void*) : Int32
  fun disconnect = disto_ble_disconnect(channel : Void*) : Int32
  fun channel_free = disto_ble_channel_free(channel : Void*) : Void
end
