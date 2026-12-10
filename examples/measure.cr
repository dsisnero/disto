# The whole point of `Disto::Session`: no platform, transport, dialect, UUID or
# packet-layout knowledge appears in this file. It runs unchanged on Linux
# (BlueZ) and macOS (CoreBluetooth).
#
#   make example
#   # or: crystal run examples/measure.cr -Dbtleplug \
#   #       --link-flags "-L$PWD/native/disto_ble/target/release \
#   #                     -ldisto_ble -Wl,-rpath,$PWD/native/disto_ble/target/release"
require "../src/disto"

{% unless flag?(:btleplug) || flag?(:linux) %}
  # Running `crystal run examples/measure.cr` on macOS/Windows skips the native
  # bridge, so the compile-time transport is missing. Say so instead of raising.
  STDERR.puts "This example needs the cross-platform transport. Run:"
  STDERR.puts
  STDERR.puts "  make example"
  STDERR.puts
  STDERR.puts "or add the flag and the bridge link flags yourself:"
  STDERR.puts
  STDERR.puts "  crystal run examples/measure.cr -Dbtleplug \\"
  STDERR.puts "    --link-flags \"-L$PWD/native/disto_ble/target/release -ldisto_ble \\"
  STDERR.puts "                  -Wl,-rpath,$PWD/native/disto_ble/target/release\""
  exit 1
{% end %}

metres = Disto::Formatter.new(Disto::Units::Metres, 3)

# `Disto.open` picks the transport for this platform, discovers the nearest
# DISTO when no identifier is given, reads its model, and applies the right
# command dialect (D-series letters or X-series `raiseEvent`).
#
# The block form always releases the device afterwards — even if the block
# raises — so the DISTO is disconnected and free for another central.
Disto.open do |disto|
  puts "model:        #{disto.display_model}"
  puts "protocol:     #{disto.profile}"
  puts "manufacturer: #{disto.manufacturer || "unknown"}"
  puts "battery:      #{disto.battery.try { |level| "#{level}%" } || "unknown"}"
  puts "capabilities: tilt=#{disto.tilt?} direction=#{disto.direction?} laser=#{disto.laser?}"

  # What the device currently holds, without firing the laser.
  if stored = disto.read_reading
    puts "stored:       #{stored.format(metres)}"
  end

  # Trigger a measurement. `measure` re-arms and retries when the instrument is
  # asleep, so this works on the first try after the DISTO has been idle.
  reading = disto.measure
  puts "measurement:  #{reading.format(metres)}"

  # Absent fields are nil, never a fabricated zero: a D-series distance has no
  # tilt, while an X-series reading at 0° is a real level measurement.
  puts "distance:     #{("%.3f" % reading.distance)} m"
  if tilt = reading.tilt
    puts "tilt:         #{("%.2f" % tilt)}°"
  else
    puts "tilt:         not reported by this model"
  end
  puts "in mm:        #{reading.format(Disto::Formatter.new(Disto::Units::Millimetres, 1))}"
  puts "in ft-in:     #{reading.format(Disto::Formatter.new(Disto::Units::FeetInches, 2))}"

  # Remote laser control only exists on the D-series dialect.
  begin
    disto.laser(true)
    puts "laser:        switched on"
    disto.laser(false)
    puts "laser:        switched off"
  rescue e : Disto::Unsupported
    puts "laser:        #{e.message}"
  end

  # Stream whatever the device sends until it is quiet for two seconds. Press
  # the DISTO's measure key while this runs.
  puts "streaming for two idle seconds (press the DISTO's measure key)..."
  disto.stream(2.seconds) { |item| puts "  #{item.format(metres)}" }
end

# The block has returned: `Disto.open` released the DISTO in an `ensure` block,
# so the GATT link is gone (Linux also clears BlueZ's trusted flag). If you need
# the session to outlive the block, use the non-block form and call `#release`
# yourself when done.
puts "released"
