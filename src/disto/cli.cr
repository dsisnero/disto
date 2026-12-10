require "./protocol"
require "./client"
require "./transport"

# Command-line front end. Kept deliberately thin: it only formats events that
# `Disto::Client` produces.
module Disto::CLI
  USAGE = <<-TEXT
    disto - Leica DISTO BLE client

    Usage:
      disto scan [--all] [SECONDS] [PREFIX]
                                        Discover nearby DISTO devices
      disto auto [--trigger MS]         Auto-discover, connect, reconnect, stream
      disto hid [EVENT_DEVICE]           Read keyboard-mode measurements (no BLE)
      disto disconnect [--auto] [ADDRESS]
                                        Disconnect and stop OS auto-reconnect
      disto probe ADDRESS               Connect and dump the GATT tree
      disto info [--auto] [ADDRESS]     Connect and print model/battery
      disto read ADDRESS UUID           Read one characteristic (hex + decoded)
      disto poll [--auto] [ADDRESS] [MS]
                                        Poll 010d and print each new measurement
      disto watch [--auto] [ADDRESS] [COMMAND]
                                        Stream decoded measurements
      disto trigger [--auto] [ADDRESS] [COMMAND]
                                        Send raiseEvent and wait for a measurement
      disto measure [--auto] [ADDRESS] [COMMAND]
                                        Alias for trigger (default raiseEvent 10)
      disto cmd [--auto] [ADDRESS] COMMAND...
                                        Send raw command(s), then print events
      disto event [--auto] [ADDRESS] N [--settle=MS]
                                        Send one raiseEvent N and report the result
      disto probe-events [--watch] [--pause=MS] [--known] [--auto] [ADDRESS] [FROM] [TO]
                                        Probe raiseEvent N and report responses
      disto serve [PORT]                Local web UI (trigger button + SSE)
      disto commands [CATEGORY]         Show the DISTO app/BLE command table
      disto help                        Show this help

    With --auto (or with the address omitted where allowed), the first device
    advertising the DISTO service/name is used. Addresses look like
    AA:BB:CC:DD:EE:FF. COMMAND is sent as plain text on the DISTO command
    characteristic (CRLF is added automatically).

    Measurement display:
      --units m|mm|cm|ft|in|ft-in   Distance unit (default m)
      --precision N                 Decimal places, 0-6 (default 3)

    Device dialect:
      detected from the model name; override with --family legacy|modern
      (or --legacy) when a D1/D110 unit reports no model name.
    TEXT

  def self.run(argv : Array(String)) : Nil
    command = argv.shift? || "help"
    case command
    when "scan"                  then scan(argv)
    when "auto"                  then auto(argv)
    when "hid"                   then hid(argv)
    when "disconnect", "release" then disconnect_device(argv)
    when "probe"                 then probe(argv)
    when "info"                  then info(argv)
    when "read"                  then read(argv)
    when "poll"                  then poll(argv)
    when "watch"                 then watch(argv)
    when "trigger"               then trigger(argv)
    when "measure"               then measure(argv)
    when "cmd"                   then cmd(argv)
    when "event"                 then event(argv)
    when "probe-events"          then probe_events(argv)
    when "serve"                 then serve(argv)
    when "commands"              then commands(argv)
    when "help", "-h", "--help"  then puts USAGE
    else
      STDERR.puts "unknown command: #{command}"
      STDERR.puts USAGE
      exit 2
    end
  end

  private def self.parse_settle_ms(argv : Array(String), default : Int32 = 400) : Int32
    settle_ms = default
    argv.reject! do |arg|
      if arg.starts_with?("--settle=")
        settle_ms = arg.split('=', 2)[1].to_i? || settle_ms
        true
      else
        false
      end
    end
    settle_ms
  end

  private def self.print_probe(probe : Disto::Client::EventProbe) : Nil
    accepted = probe.response.try(&.includes?("!")) ? "yes" : "no"
    response = probe.response || "-"
    measurement = probe.measurement.try { |reading| "#{reading.distance.round(4)} m" } || ""
    puts "%-5d  %-8s  %-24s %s" % [probe.event, accepted, response, measurement]
  end

  private def self.event(argv : Array(String)) : Nil
    settle_ms = parse_settle_ms(argv)
    auto = !argv.delete("--auto").nil?
    address = optional_address(argv, auto)
    n = argv.shift?.try(&.to_i?) || 10

    with_client(address) do |client|
      client.startup
      sleep 0.4.seconds
      puts "EVENT  ACCEPTED  RESPONSE                 MEASUREMENT"
      client.probe_events([n], settle_ms.milliseconds) { |probe| print_probe(probe) }
    end
  end

  private def self.probe_events(argv : Array(String)) : Nil
    settle_ms = parse_settle_ms(argv)
    pause_ms = 1500
    argv.reject! do |arg|
      if arg.starts_with?("--pause=")
        pause_ms = arg.split('=', 2)[1].to_i? || pause_ms
        true
      else
        false
      end
    end
    watch = !argv.delete("--watch").nil?
    before_send = if watch
                    ->(n : Int32) {
                      puts "--> raiseEvent #{n} (watch the DISTO)"
                      STDOUT.flush
                      sleep pause_ms.milliseconds
                    }
                  end
    auto = !argv.delete("--auto").nil?
    address = optional_address(argv, auto)
    from = argv.shift?.try(&.to_i?) || 0
    to = argv.shift?.try(&.to_i?) || 40
    from, to = to, from if from > to

    values = (from..to).to_a
    known = !argv.delete("--known").nil?
    if known
      {100, 200, 300}.each { |event_number| values << event_number unless values.includes?(event_number) }
    end

    with_client(address) do |client|
      client.startup
      sleep 0.4.seconds
      suffix = known ? " (+100,200,300)" : ""
      puts "probing raiseEvent #{from}..#{to}#{suffix}, settle #{settle_ms} ms"
      puts "EVENT  ACCEPTED  RESPONSE                 MEASUREMENT"

      client.probe_events(values, settle_ms.milliseconds, before_send) { |probe| print_probe(probe) }
    end
  end

  private def self.serve(argv : Array(String)) : Nil
    port = argv.shift?.try(&.to_i?) || 8080
    engine = Disto::Auto.new(new_transport)
    engine.start
    Signal::INT.trap do
      engine.stop
      exit 0
    end
    Disto::Web.new(engine, port).start
  end

  private def self.commands(argv : Array(String)) : Nil
    Disto::Commands.print(argv.shift?)
  end

  # Disconnect and release the DISTO. On BlueZ this clears the trusted flag so
  # bluetoothd stops reconnecting; the device is then free for another host.
  private def self.disconnect_device(argv : Array(String)) : Nil
    auto = !argv.delete("--auto").nil?
    address = optional_address(argv, auto) || cached_address
    transport = new_transport
    if address.nil?
      print "looking for DISTO... "
      device = transport.find(10.seconds)
      unless device
        STDERR.puts "no DISTO found (wake it and retry, or pass ADDRESS)"
        close(transport)
        exit 1
      end
      address = device.address
      puts "#{address} #{device.name || ""}"
    end
    transport.release(address)
    puts "released #{address} (disconnected; auto-reconnect disabled where supported)"
    close(transport)
  end

  # Last address used by `auto`, so `disto disconnect` needs no arguments.
  private def self.cached_address : String?
    base = ENV["XDG_CONFIG_HOME"]? || File.join(ENV["HOME"]? || ".", ".config")
    path = File.join(base, "disto", "address")
    return nil unless File.exists?(path)
    value = File.read(path).strip
    value.empty? ? nil : value
  rescue
    nil
  end

  private def self.scan(argv : Array(String)) : Nil
    all = !argv.delete("--all").nil? || !argv.delete("-a").nil?
    seconds = argv.shift?.try(&.to_f?) || 5.0
    prefix = all ? "" : (argv.shift? || "DISTO")
    transport = new_transport
    devices = transport.scan(seconds.seconds, prefix)
    if devices.empty?
      puts "No DISTO devices found."
      puts "Check that the DISTO shows a Bluetooth icon and is not connected to a phone app."
      puts macos_scan_hint
    else
      puts "ADDRESS              RSSI  NAME"
      devices.sort_by(&.address).each do |device|
        services = device.service_uuids
        suffix = services.empty? ? "" : "  [#{services.join(", ")}]"
        puts "%-20s %4s  %s%s" % [device.address, device.rssi || "-", device.name || "(unnamed)", suffix]
      end
    end
    close(transport)
  end

  private def self.auto(argv : Array(String)) : Nil
    formatter = formatter_from(argv)
    trigger_ms = parse_trigger_ms(argv)
    engine = Disto::Auto.new(new_transport)
    engine.start
    Signal::INT.trap do
      engine.stop
      exit 0
    end

    if trigger_ms && trigger_ms > 0
      spawn do
        loop do
          engine.trigger
          sleep trigger_ms.milliseconds
        end
      end
    end

    loop do
      select
      when state = engine.states.receive
        puts "#{timestamp} #{state}"
      when measurement = engine.measurements.receive
        puts "#{timestamp} #{formatter.format_measurement(measurement)}"
      when error = engine.errors.receive
        STDERR.puts "#{timestamp} #{error}"
      end
    end
  end

  # auto            -> stream only (button / indications)
  # auto 2000       -> host-trigger every 2 s
  # auto --trigger 2000
  private def self.parse_trigger_ms(argv : Array(String)) : Int32?
    arg = argv.shift?
    return nil unless arg
    if arg.starts_with?("--trigger")
      if arg.includes?('=')
        arg.split('=', 2)[1].to_i?
      else
        argv.shift?.try(&.to_i?)
      end
    else
      arg.to_i?
    end
  end

  private def self.hid(argv : Array(String)) : Nil
    path = argv.shift?
    reader = Disto::HID::Reader.new(path)
    puts "reading #{reader.path} (Ctrl-C to stop)"
    reader.each_measurement do |measurement|
      puts "#{measurement.text}  =>  #{"%.4f" % measurement.metres} m"
    end
  rescue e
    STDERR.puts "error: #{e.message}"
    STDERR.puts "The DISTO keyboard device needs read permission. Either:"
    STDERR.puts "  sudo usermod -aG input $USER   (then log out/in)"
    STDERR.puts "  # or install contrib/99-disto-hid.rules"
    exit 1
  end

  private def self.probe(argv : Array(String)) : Nil
    address = require_address(argv)
    transport = new_transport
    tree = transport.probe(address, 20.seconds)
    if tree.empty?
      puts "connected, but no GATT services were resolved"
    else
      tree.sort_by { |(service, _)| service }.each do |(service, characteristics)|
        puts service
        characteristics.sort.each { |uuid| puts "  #{uuid}" }
      end
      if tree.any? { |(service, _)| service == Disto::Protocol::SERVICE }
        puts "\nDISTO service found."
      else
        puts "\nNo DISTO service (#{Disto::Protocol::SERVICE}) on this device."
      end
    end
    close(transport)
  end

  private def self.info(argv : Array(String)) : Nil
    formatter = formatter_from(argv)
    auto = !argv.delete("--auto").nil?
    family = family_from(argv)
    with_session(optional_address(argv, auto), family) do |session|
      puts "model:        #{session.model || "unknown"}"
      puts "manufacturer: #{session.manufacturer || "unknown"}"
      puts "protocol:     #{session.profile}"
      puts "capabilities: #{capabilities(session)}"
      battery = session.battery
      puts "battery:      #{battery.try { |level| "#{level}%" } || "unknown"}"
      # Observed on the X4-1: the link drops shortly after a 3% report.
      puts "warning:      battery is nearly flat; the DISTO drops the BLE link" if battery && battery < 10
      puts "notify:       #{session.subscribed.size} subscribed, #{session.subscribe_failures.size} failed"
      if reading = safe { session.read_reading }
        puts "measurement:  #{reading.format(formatter)}"
      end
    end
  end

  private def self.read(argv : Array(String)) : Nil
    auto = !argv.delete("--auto").nil?
    address = optional_address(argv, auto)
    uuid = argv.shift?
    unless uuid
      STDERR.puts "missing characteristic UUID"
      exit 2
    end
    with_client(address) do |client|
      data = client.transport.read(uuid)
      if data
        puts data.map { |byte| "%02x" % byte }.join(' ')
        if event = Disto::Protocol.decode(uuid, data)
          puts format_event(event)
        end
      else
        puts "no value"
      end
    end
  end

  private def self.poll(argv : Array(String)) : Nil
    formatter = formatter_from(argv)
    auto = !argv.delete("--auto").nil?
    address = optional_address(argv, auto)
    interval_ms = argv.shift?.try(&.to_i?) || 1000
    with_client(address) do |client|
      puts "model:   #{safe { client.model_name } || "?"}"
      puts "battery: #{safe { client.battery_level.try { |level| "#{level}%" } } || "?"}"
      puts "notify:  #{client.subscribed.size} subscribed, #{client.subscribe_failures.size} failed"
      puts "polling 010d every #{interval_ms} ms (Ctrl-C to quit and disconnect)"
      quit = false
      Signal::INT.trap { quit = true }
      last : Bytes? = nil
      until quit
        begin
          data = client.transport.read(Disto::Protocol::BASIC_MEASUREMENT_VALUES, 3.seconds)
          if data && data != last
            last = data
            if event = Disto::Protocol.decode(Disto::Protocol::BASIC_MEASUREMENT_VALUES, data)
              puts format_event(event, formatter)
            else
              puts data.map { |byte| "%02x" % byte }.join(' ')
            end
          end
        rescue e
          puts "read error: #{e.message}"
        end
        sleep interval_ms.milliseconds
      end
    end
  end

  private def self.watch(argv : Array(String)) : Nil
    formatter = formatter_from(argv)
    auto = !argv.delete("--auto").nil?
    address = optional_address(argv, auto)
    command = argv.shift?
    with_client(address) do |client|
      puts "notify: #{client.subscribed.size} subscribed, #{client.subscribe_failures.size} failed"
      client.startup
      sleep 0.4.seconds
      client.send_command(command) if command

      quit = false
      Signal::INT.trap { quit = true }
      puts "watching #{address || client.address || "DISTO"} " \
           "(Ctrl-C to quit and disconnect)"
      until quit
        if event = client.next_event(1.second)
          puts format_event(event, formatter)
        end
      end
    end
  end

  private def self.trigger(argv : Array(String)) : Nil
    formatter = formatter_from(argv)
    auto = !argv.delete("--auto").nil?
    family = family_from(argv)
    address = optional_address(argv, auto)
    command = argv.shift?
    with_session(address, family) do |session|
      reading = if command
                  session.send(command)
                  session.reading(15.seconds)
                else
                  session.measure?(15.seconds)
                end
      if reading
        puts reading.format(formatter)
      else
        STDERR.puts "no measurement received from #{session.display_model}"
        exit 1
      end
    end
  end

  private def self.measure(argv : Array(String)) : Nil
    trigger(argv)
  end

  private def self.cmd(argv : Array(String)) : Nil
    auto = !argv.delete("--auto").nil?
    address = optional_address(argv, auto)
    commands = argv
    if commands.empty?
      STDERR.puts "cmd needs at least one COMMAND"
      exit 2
    end
    with_client(address) do |client|
      commands.each { |command| client.send_command(command) }
      deadline = Time.instant + 5.seconds
      while Time.instant < deadline
        if event = client.next_event(500.milliseconds)
          puts format_event(event)
        end
      end
    end
  end

  # Connect through the public API (`Disto::Session`), print progress the way
  # `connect` does, and always release the device when the block returns. This
  # is the path that hides transport and dialect differences; the raw `Client`
  # is only used by the diagnostic commands.
  private def self.with_session(address : String?,
                                family : Disto::Profile::Family?,
                                & : Disto::Session ->) : Nil
    transport = new_transport
    hinted = address
    unless hinted
      print "looking for DISTO... "
      if device = Disto::Session.find(transport, 20.seconds)
        puts "#{device.address} #{device.name || ""}"
        hinted = device.address
      else
        transport.close
        STDERR.puts "no DISTO found (wake it so its display is on and retry)"
        STDERR.puts macos_scan_hint
        exit 1
      end
    end
    print "connecting to #{hinted}... "
    Disto::Session.open(hinted, transport, family) do |session|
      puts "ok (#{session.profile})"
      yield session
    end
  end

  # Parse `--family legacy|modern|unknown` or the `--legacy` shorthand.
  private def self.family_from(argv : Array(String)) : Disto::Profile::Family?
    return Disto::Profile::Family::Legacy if argv.delete("--legacy")

    i = 0
    while i < argv.size
      arg = argv[i]
      if arg == "--family"
        if value = argv[i + 1]?
          family = Disto::Profile::Family.parse?(value)
          argv.delete_at(i)
          argv.delete_at(i)
          return family
        end
      elsif arg.starts_with?("--family=")
        family = Disto::Profile::Family.parse?(arg.split('=', 2)[1])
        argv.delete_at(i)
        return family
      end
      i += 1
    end
    nil
  end

  private def self.capabilities(session : Disto::Session) : String
    names = [] of String
    names << "laser" if session.laser?
    names << "tilt" if session.tilt?
    names << "direction" if session.direction?
    names.empty? ? "distance only" : names.join(", ")
  end

  # Connect for a one-shot command and always release the device afterwards,
  # so the CLI does not leave the DISTO connected (or trusted) after it exits.
  private def self.with_client(address : String?, & : Disto::Client -> T) : T forall T
    client = connect(address)
    begin
      yield client
    ensure
      client.release
    end
  end

  private def self.connect(address : String?) : Disto::Client
    transport = new_transport
    addr = address || find_address(transport)
    client = Disto::Client.new(transport)
    print "connecting to #{addr}... "
    client.connect(addr)
    puts "ok"
    client
  end

  private def self.find_address(transport : Disto::Transport) : String
    print "looking for DISTO... "
    device = transport.find(20.seconds)
    unless device
      transport.close
      STDERR.puts "no DISTO found (wake it so its display is on and retry)"
      STDERR.puts macos_scan_hint
      exit 1
    end
    puts "#{device.address} #{device.name || ""}"
    device.address
  end

  # CoreBluetooth hides device MAC addresses and gates access behind a
  # per-application privacy prompt; both confuse first-run failures.
  private def self.macos_scan_hint : String
    {% if flag?(:darwin) %}
      "macOS: devices are listed by CoreBluetooth UUID (no MAC addresses); " \
      "if the list is empty, allow Bluetooth for this terminal in " \
      "System Settings > Privacy & Security > Bluetooth."
    {% else %}
      "Linux: check `bluetoothctl show` (powered on) and `hcitool con`."
    {% end %}
  end

  # Consume an address unless --auto was used. A missing address also means
  # auto-discovery.
  private def self.optional_address(argv : Array(String), auto : Bool) : String?
    return nil if auto
    argv.shift?
  end

  private def self.require_address(argv : Array(String)) : String
    address = argv.shift?
    unless address
      STDERR.puts "missing device address"
      exit 2
    end
    address
  end

  # Parse --units / --precision (and --units=... / --precision=...).
  private def self.formatter_from(argv : Array(String)) : Disto::Formatter
    units = Disto::Units::Metres
    precision = 3
    i = 0
    while i < argv.size
      arg = argv[i]
      if arg == "--units"
        if value = argv[i + 1]?
          units = Disto::Units.parse?(value) || units
          argv.delete_at(i)
          argv.delete_at(i)
          next
        end
      elsif arg == "--precision"
        if value = argv[i + 1]?
          precision = value.to_i? || precision
          argv.delete_at(i)
          argv.delete_at(i)
          next
        end
      elsif arg.starts_with?("--units=")
        units = Disto::Units.parse?(arg.split('=', 2)[1]) || units
        argv.delete_at(i)
        next
      elsif arg.starts_with?("--precision=")
        precision = arg.split('=', 2)[1].to_i? || precision
        argv.delete_at(i)
        next
      end
      i += 1
    end
    Disto::Formatter.new(units, precision)
  end

  private def self.safe(& : -> T) : T? forall T
    yield
  rescue
    nil
  end

  private def self.new_transport : Disto::Transport
    Disto::Transport.default
  end

  private def self.close(transport : Disto::Transport) : Nil
    transport.close
  end

  private def self.timestamp : String
    Time.local.to_s("%H:%M:%S")
  end

  def self.format_event(event : Protocol::Event, formatter : Formatter = Formatter.new) : String
    "#{event.characteristic}: #{format_value(event, formatter)}"
  end

  private def self.format_value(event : Protocol::Event, formatter : Formatter) : String
    value = event.value
    case value
    when Protocol::BasicMeasurement
      formatter.format_measurement(value)
    when Float32
      case event.characteristic
      when .inclination?, .horizontal_incline?, .vertical_incline?, .geographic_direction?
        "%.2f deg" % (value.to_f64 * 180.0 / Math::PI)
      else
        "%.4f m" % value
      end
    when Protocol::UnitCode
      value.to_s
    when Protocol::Quaternion
      "x=%.3f y=%.3f z=%.3f w=%.3f" % [value.x, value.y, value.z, value.w]
    when Protocol::Magnetometer
      "x=%.3f y=%.3f z=%.3f" % [value.x, value.y, value.z]
    when String
      if event.characteristic.com_event? && (number = value.to_i?)
        name = Protocol::Command.event_name(number)
        name ? "#{value} (#{name})" : "#{value} (unknown event)"
      else
        value
      end
    when UInt8
      "#{value}%"
    when Bytes
      hexdump(value)
    else
      value.to_s
    end
  end

  private def self.format_measurement(m : Protocol::BasicMeasurement) : String
    "#%d: %.3f m, tilt %.2f deg, dir %.2f deg" % [
      m.counter,
      m.distance,
      m.inclination_deg,
      m.direction.to_f64 * 180.0 / Math::PI,
    ]
  end

  private def self.hexdump(bytes : Bytes) : String
    bytes.map { |byte| "%02x" % byte }.join(' ')
  end
end
