require "./protocol"

module Disto
  # Parsing for the tab-separated device dumps emitted by native transports
  # (`disto_ble_devices_dump` and friends):
  #
  #     id \t name \t rssi \t paired \t service-uuid,service-uuid
  #
  # Pure and testable without Bluetooth.
  module DeviceDump
    def self.parse(text : String, name_prefix : String = "DISTO") : Array(Device)
      devices = [] of Device
      text.each_line do |line|
        parts = line.split('\t', 5)
        next if parts.size < 5

        id = parts[0]
        next if id.empty?

        name = parts[1]
        rssi = parts[2].to_i16?
        services = parts[4].split(',').compact_map do |uuid|
          uuid.empty? ? nil : uuid.downcase
        end

        matches = name_prefix.empty? ||
                  name.upcase.includes?(name_prefix.upcase) ||
                  services.includes?(Protocol::SERVICE)
        next unless matches
        devices << Device.new(id, name.empty? ? nil : name, rssi, services)
      end
      devices
    end
  end
end
