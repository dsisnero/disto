module Disto
  # Command catalogue recovered from the official Leica DISTO Plan SDK
  # (`assets/disto-sdk-commands/commands.json`), plus the D-series serial set
  # documented by FablabPPR/leica-disto-transfer.
  #
  # Channels differ by family: X-series commands are ASCII + CRLF on `0120`
  # (replies `0121`/`0122`, `0109` sometimes present); D-series commands are
  # bare ASCII on `0109`. `Disto::Profile` encodes that split.
  module Commands
    record Entry, category : String, name : String, payload : String, note : String

    ALL = [
      Entry.new("measure", "Event 0-3", "raiseEvent 0..3", "accepted; effect TBD (laser/key?)"),
      Entry.new("measure", "Event 10", "raiseEvent 10", "measure; desktop also uses it as laser-on"),
      Entry.new("measure", "Event 11-12", "raiseEvent 11..12", "trigger on X4; 12 is harmful on X3"),
      Entry.new("measure", "Event 13", "raiseEvent 13", "drops the BLE link; avoid"),
      Entry.new("measure", "Event 14-29", "raiseEvent 14..29", "accepted; effect TBD"),
      Entry.new("measure", "Event 30-40", "raiseEvent 30..40", "rejected: @E_INVALID_PARAM"),
      Entry.new("measure", "Event 100", "raiseEvent 100", "enable reporting (X3); measure-plan; accepted X4"),
      Entry.new("measure", "Event 200", "raiseEvent 200", "smart-room mode"),
      Entry.new("measure", "Event 300", "raiseEvent 300", "base/app mode; send before triggers"),
      Entry.new("measure", "Event 400", "raiseEvent 400", "X3 keepalive; X4 rejects as invalid"),
      Entry.new("measure", "Distance", "g", "D-series measure (0109, no CRLF); rejected on X4-1"),
      Entry.new("measure", "DistanceAndAngle", "gi", "D-series measure + angle"),
      Entry.new("measure", "AngleOnly", "iv", "D-series angle only"),
      Entry.new("measure", "TrackingStart", "t", "legacy; rejected on X4-1"),
      Entry.new("measure", "TrackingStop", "s", "legacy; rejected on X4-1"),
      Entry.new("measure", "LaserOn", "o", "D-series laser on; rejected on X4-1 firmware"),
      Entry.new("measure", "LaserOff", "p", "D-series laser off; rejected on X4-1 firmware"),
      Entry.new("info", "GetSoftwareVersion", "getSoftwareVersion app", "replies getSoftwareVersion:<ver>"),
      Entry.new("info", "GetSoftwareVersionEDM", "getSoftwareVersion edm", "EDM firmware"),
      Entry.new("info", "GetSoftwareVersionFTA", "getSoftwareVersion fta", "FTA firmware"),
      Entry.new("info", "GetSerial", "getSerial", "serial number"),
      Entry.new("info", "GetSerialApp", "getSerial app", "app serial"),
      Entry.new("info", "GetBrand", "getBrand", "brand string"),
      Entry.new("info", "GetID", "getID", "device id"),
      Entry.new("update", "UpdateActivate", "activate", "firmware update handshake"),
      Entry.new("update", "UpdateWrite", "update write", "firmware data"),
      Entry.new("update", "UpdateChecksum", "update checksum", "firmware checksum"),
      Entry.new("update", "InUpdateMode", "inSwdMode", "query update mode"),
      Entry.new("update", "SendData", "senddata", "send firmware data"),
      Entry.new("update", "UpdateSetFlag", "updateSetFlag", "set update flag"),
      Entry.new("update", "ResetDevice", "reset", "reboot the DISTO"),
      Entry.new("legacy", "Ping", "a", "old serial set; rejected on X4-1"),
      Entry.new("legacy", "Measure", "g", "old serial set; rejected on X4-1"),
      Entry.new("legacy", "LaserOn", "o", "old serial set; rejected on X4-1"),
      Entry.new("legacy", "LaserOff", "p", "old serial set; rejected on X4-1"),
      Entry.new("legacy", "Tracking", "t", "old serial set; rejected on X4-1"),
      Entry.new("legacy", "StopTracking", "s", "old serial set; rejected on X4-1"),
      Entry.new("legacy", "Clear", "c", "old serial set; rejected on X4-1"),
      Entry.new("uuid", "DISTO_SERVICE", "3ab10100-f831-4395-b29d-570977d5bf94", "primary service"),
      Entry.new("uuid", "DS_DISTANCE", "3ab10101-...", "legacy scalar distance"),
      Entry.new("uuid", "DS_DISTANCE_UNIT", "3ab10102-...", "legacy distance unit"),
      Entry.new("uuid", "DS_INCLINATION", "3ab10103-...", "legacy inclination"),
      Entry.new("uuid", "DS_INCLINATION_UNIT", "3ab10104-...", "legacy inclination unit"),
      Entry.new("uuid", "DS_DIRECTION", "3ab10105-...", "legacy direction"),
      Entry.new("uuid", "DS_DIRECTION_UNIT", "3ab10106-...", "legacy direction unit"),
      Entry.new("uuid", "DS_HORIZONTAL_INCLINE", "3ab10107-...", "legacy"),
      Entry.new("uuid", "DS_VERTICAL_INCLINE", "3ab10108-...", "legacy"),
      Entry.new("uuid", "DS_COMMAND", "3ab10109-...", "legacy command channel"),
      Entry.new("uuid", "DS_RESPONSE", "3ab1010a-...", "legacy response"),
      Entry.new("uuid", "DS_MODEL_NAME", "3ab1010c-...", "model name"),
      Entry.new("uuid", "IMU_BASIC_MEASUREMENTS", "3ab1010d-...", "measurement packet"),
      Entry.new("uuid", "IMU_P2P", "3ab1010f-...", "point-to-point"),
      Entry.new("uuid", "IMU_QUATERNION", "3ab10110-...", "IMU quaternion"),
      Entry.new("uuid", "IMU_ACC_AND_ROT", "3ab10111-...", "IMU acc/rot"),
      Entry.new("uuid", "IMU_MAGNETOMETER", "3ab10112-...", "magnetometer"),
      Entry.new("uuid", "IMU_DISTOCOM_RECEIVE", "3ab10120-...", "command channel (write)"),
      Entry.new("uuid", "IMU_DISTOCOM_TRANSMIT", "3ab10121-...", "DistoCom replies"),
      Entry.new("uuid", "IMU_DISTOCOM_EVENT", "3ab10122-...", "DistoCom events"),
      Entry.new("uuid", "DS_KEY_EVENT", "3ab10130-...", "newer SDK; not on tested X4-1"),
      Entry.new("uuid", "DS_GENERAL_EVENTS", "3ab10131-...", "newer SDK; not on tested X4-1"),
      Entry.new("uuid", "DS_LED_CONTROL", "3ab10132-...", "newer SDK; not on tested X4-1"),
      Entry.new("uuid", "DS_SET_PASSWORD", "3ab10133-...", "newer SDK; not on tested X4-1"),
      Entry.new("uuid", "DS_DEVICE_NAME", "3ab10134-...", "newer SDK; not on tested X4-1"),
      Entry.new("event", "BtUnknownEventOrStatus", "COM_EVENT 0", "3ab10122; X3 enum"),
      Entry.new("event", "BtEventOk", "COM_EVENT 1", "3ab10122"),
      Entry.new("event", "BtEventBack", "COM_EVENT 2", "3ab10122"),
      Entry.new("event", "BtEventCancel", "COM_EVENT 3", "3ab10122"),
      Entry.new("event", "BtDiscoConnected", "COM_EVENT 4", "3ab10122"),
      Entry.new("event", "BtDiscoConnectedCalibrated", "COM_EVENT 5", "3ab10122"),
      Entry.new("event", "BtDiscoDisconnected", "COM_EVENT 6", "3ab10122"),
      Entry.new("event", "BtDiscoError", "COM_EVENT 7", "3ab10122"),
      Entry.new("event", "BtDiscoMoveAlert", "COM_EVENT 8", "3ab10122"),
      Entry.new("event", "BtRaiseEventAck", "COM_EVENT 9", "3ab10122"),
      Entry.new("event", "LevelStatusNotLeveled", "COM_EVENT 10", "3ab10122"),
      Entry.new("event", "LevelStatusLeveled", "COM_EVENT 11", "3ab10122"),
      Entry.new("event", "BtSoftwareVersion", "COM_EVENT 12", "3ab10122"),
      Entry.new("event", "wire 14", "COM_EVENT 14", "observed; not in X3 enum"),
    ]

    def self.print(filter : String? = nil, io : IO = STDOUT) : Nil
      entries = filter ? ALL.select { |entry| entry.category == filter } : ALL
      io.puts "%-9s %-24s %-40s %s" % ["CATEGORY", "NAME", "PAYLOAD", "NOTE"]
      entries.each do |entry|
        io.puts "%-9s %-24s %-40s %s" % [entry.category, entry.name, entry.payload, entry.note]
      end
      io.puts
      io.puts "Wire format: X-series ASCII + CRLF on 0120 (replies 0121/0122);"
      io.puts "             D-series bare ASCII on 0109 (g/gi/iv/o/p)."
    end
  end
end
