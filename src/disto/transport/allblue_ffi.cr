{% if flag?(:darwin) %}
  @[Link(ldflags: "-Lvendor/allblue/lib -lallblue_shim -lallblue -Wl,-rpath,@loader_path/../vendor/allblue/lib")]
{% else %}
  @[Link(ldflags: "-Lvendor/allblue/lib -lallblue_shim -lallblue -Wl,-rpath,$ORIGIN/../vendor/allblue/lib")]
{% end %}
lib LibAllblue
  TRANSPORT_BLE         =  1
  WRITE_CHUNKED         =  2
  STATE_CONNECTED       =  1
  STATUS_OK             =  0
  STATUS_TIMEOUT        = -4
  STATUS_DISCONNECTED   = -5
  STATUS_PACKET_TOO_BIG = -6

  fun abi_version = allblue_abi_version : UInt32

  # C shim: discovery with a native no-op callback + device dump.
  fun scan_start = disto_allblue_scan_start : Int32
  fun scan_stop = disto_allblue_scan_stop : Void
  fun dump_devices = disto_allblue_devices_dump(buf : UInt8*, cap : LibC::SizeT) : LibC::SizeT
  fun open_ble = disto_allblue_open_ble(device_id : UInt8*, service_uuid : UInt8*,
                                        write_uuid : UInt8*, notify_uuid : UInt8*,
                                        timeout_ms : UInt32, out_ch : Void**) : Int32

  fun channel_read = allblue_channel_read(ch : Void*, buf : UInt8*, cap : LibC::SizeT,
                                          timeout_ms : UInt32, out_read : LibC::SizeT*) : Int32
  fun write_characteristic = allblue_ble_write_characteristic(ch : Void*, characteristic_uuid : UInt8*,
                                                              response : Int32, write_mode : Int32,
                                                              data : UInt8*, len : LibC::SizeT) : Int32
  fun read_characteristic = allblue_ble_read_characteristic(ch : Void*, service_uuid : UInt8*,
                                                            characteristic_uuid : UInt8*,
                                                            buf : UInt8*, cap : LibC::SizeT,
                                                            timeout_ms : UInt32, out_read : LibC::SizeT*) : Int32
  fun channel_state = allblue_channel_state(ch : Void*) : Int32
  fun channel_close = allblue_channel_close(ch : Void*) : Int32
  fun channel_free = allblue_channel_free(ch : Void*) : Void
  fun last_error_message = allblue_last_error_message : UInt8*
end
