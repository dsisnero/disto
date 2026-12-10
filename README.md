# disto

Crystal client for **Leica DISTO** laser distance meters over Bluetooth LE.

The protocol layer is pure Crystal, the Linux transport talks to BlueZ over
D-Bus, and a small CLI drives the device. This was written against the
DISTO X-series BLE profile (X3/X4 share the same GATT service as the D2 family).

## Documentation

- [Architecture](docs/architecture.md)
- [Development](docs/development.md)
- [macOS setup](docs/macos.md)
- [Coding Guidelines](docs/coding-guidelines.md)
- [Testing](docs/testing.md)
- [PR Workflow](docs/pr-workflow.md)
- [Resuming work](docs/resuming.md)
- [Changelog](CHANGELOG.md)
- [Leica device/protocol notes](LEICA.md)

## Status

| Platform | Transport | Status |
|----------|-----------|--------|
| Linux    | btleplug over BlueZ (`native/disto_ble`) — **default** | **working** |
| Linux    | native BlueZ over D-Bus (`libdbus`) — opt-in | **working** |
| macOS    | btleplug over CoreBluetooth — **default** | **working** ([docs/macos.md](docs/macos.md)) |
| Windows  | btleplug over WinRT — **default** | untested |
| iOS      | — | **not possible in Crystal** |

One binary covers all three platforms: `make build` compiles the btleplug
bridge in and selects it by default; `DISTO_TRANSPORT=bluez` switches to the
native BlueZ backend on Linux, and `make build-bluez` produces a BlueZ-only
binary where Rust is unavailable.

**iOS:** Crystal cannot compile or run on iOS (no Apple target/runtime). An iOS
app must be written in Swift; the GATT UUIDs, packet layout and command strings
in `src/disto/protocol.cr` are directly reusable there.

## The device

The DISTO X4 advertises a custom GATT service:

```text
Service  3ab10100-f831-4395-b29d-570977d5bf94
```

Notable characteristics (all share the same `f831-4395-b29d-570977d5bf94` base):

| UUID suffix | Name | Direction | Payload |
|-------------|------|-----------|---------|
| `0101` | Distance | notify | `f32` little-endian, metres |
| `0102` | Distance unit | notify | `u16` |
| `0103` | Inclination | notify | `f32` little-endian, radians |
| `010d` | **Basic measurement** | notify | 20 bytes, see below |
| `0109` | **Command** | write | UTF-8 text, CRLF-terminated |
| `010a` | State response | notify | text |
| `0120`–`0122` | Serial-over-BLE | notify/write | text |

The 20-byte basic-measurement packet is:

```text
offset  size  field
0       4     distance        f32 LE, metres
4       4     inclination     f32 LE, radians
8       4     direction       f32 LE, radians (compass models)
12      2     distance unit   u16 code (9 = metres)
14      2     inclination unit u16 code (24 = radians)
16      2     direction unit  u16
18      2     counter + flags (low 14 bits = sequence counter)
```

On the X-series, subscribe to every notifiable characteristic in the service;
the measurement is pushed on `010d` when the physical button is pressed.

### DISTO X4-1 (tested on hardware)

The X4-1 exposes a smaller, different set than the D2 family:

```text
3ab10100-...  DISTO service
  3ab1010c     Model name              read
  3ab1010d     Basic measurement       read, indicate
  3ab1010f     Point-to-point          read, indicate
  3ab10110     IMU quaternion          read, indicate
  3ab10111     IMU acc/rot             read, notify
  3ab10112     Magnetometer            read, indicate
  3ab10120     Serial receive          write        <- command channel
  3ab10121     Serial transmit         read, notify
  3ab10122     Serial event            read, notify
```

There is **no `0109` Command** characteristic and no individual distance /
inclination characteristics. Commands are ASCII lines terminated with CRLF,
written to `0120`; replies arrive on `0121` (serial transmit) and `0122`
(serial event).

#### App mode (BLE) — verified on X4-1 firmware 1.2.1.49

App mode requires a **bond**. An unencrypted link connects but never answers;
`hcitool con` must show `AUTH ENCRYPT`.

```sh
bluetoothctl pair F8:85:5C:59:F6:31    # once
```

Verified commands (payloads on `0120`):

| Command | Effect |
|---------|--------|
| `raiseEvent 300` | enter base/app mode (send first) |
| `raiseEvent 10` / `11` / `12` | trigger a measurement |
| `raiseEvent 100` | start measure plan |
| `raiseEvent 200` | start smart room |
| `getSoftwareVersion app` | replies `getSoftwareVersion:1.2.1.49` |
| `g`, `o`, `p`, `t`, `s` | rejected as `@E_UNKNOWN_CMD` on this firmware |

Measurements arrive on `010d` as indications and decode to metres/degrees.

```sh
# trigger a measurement from the host and print it
bin/disto trigger ADDRESS
bin/disto trigger ADDRESS "raiseEvent 11"

# trigger and keep streaming
bin/disto watch ADDRESS "raiseEvent 10"

# raw command / response session
bin/disto cmd ADDRESS "getSoftwareVersion app" "raiseEvent 300"
```

#### Keyboard mode (fallback)

The X4-1 also acts as a Bluetooth Classic keyboard and only transmits when
**Autosend** is on. This needs no BLE app connection:

1. FUNC/gear → **Bluetooth Settings**
2. **4/5 Termination** → **ENTER**
3. **5/5 Autosend** → **ON**

Then read the keystrokes with `disto hid`:

```sh
sudo groupadd -f disto
sudo usermod -aG disto "$USER"          # log out/in afterwards
sudo cp contrib/99-disto-hid.rules /etc/udev/rules.d/
sudo udevadm control --reload-rules
sudo udevadm trigger --subsystem-match=input

sg disto -c './bin/disto hid'           # until you log out/in
bin/disto hid                           # afterwards
```

Output:

```text
8'1''        => 2.4638 m
7'1'' 13/16  => 2.1796 m
3'2'' 19/32  => 0.9803 m
```

This needs no BLE connection from the app — the DISTO's own keyboard bond
does the transport.

Commands are plain text with `\r\n`: `getSoftwareVersion app`,
`raiseEvent 300`, and `raiseEvent 10/11/12` to measure. On the X4-1 the
classic single-letter set is rejected.

## Build

```sh
shards install
make build              # -> bin/disto (btleplug: BlueZ/CoreBluetooth/WinRT)
crystal spec            # 81 examples
make example            # examples/measure.cr through Disto::Session
```

Optimized builds:

```sh
make release            # --release, dynamic bridge -> bin/disto-release
make build-static       # --release + bridge linked statically -> bin/disto-static
```

`make build-static` links `libdisto_ble.a` instead of the dylib/shared object,
so the binary has no `libdisto_ble` dependency and runs from anywhere (it still
links libc, libgc and OpenSSL dynamically). On macOS it needs
`-framework CoreBluetooth -framework Foundation`, which the Makefile adds.

A fully static binary (`crystal build --static`) is **Linux-only**: macOS has
no static libc, so the link fails with `library 'crt0.o' not found`. On Linux
it additionally requires a static libc (musl or glibc-static).

`make build` compiles the single binary used on every platform: BLE goes through
`native/disto_ble`, a Rust crate that exposes a blocking C ABI over
[btleplug](https://github.com/deviceplug/btleplug). It needs Rust (and, on
Linux, `libdbus-1-dev`).

```sh
sudo apt install libdbus-1-dev   # Linux build dependency of the Rust bridge
make native                      # cargo build --release
make build                       # -> bin/disto
make test-btleplug
```

Without Rust, build the BlueZ-only binary instead (Linux):

```sh
make build-bluez                 # -> bin/disto-bluez
```

macOS prerequisites:

```sh
xcode-select --install           # clang + linker
brew install crystal             # Crystal >= 1.22.3
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
make build                       # or `make macos`, which is an alias
```

Full walkthrough, including the macOS Bluetooth permission prompt, pairing and
CoreBluetooth UUID identifiers: [docs/macos.md](docs/macos.md).

Runtime requirements (Linux):

- BlueZ with `bluetoothd` running (`systemctl status bluetooth`)
- the D-Bus system bus
- `libdbus-1.so.3` (already pulled in by BlueZ; `libdbus-1-3` on Debian/Ubuntu)

`libdbus-1-dev` is only needed to build the Rust bridge (`make native`).

## Transport

One binary, one CLI, three platforms. `Disto::Transport.default` picks
btleplug whenever it is compiled in — which `make build` always does — and
falls back to the native BlueZ transport for a `make build-bluez` build on
Linux. Force a backend with `DISTO_TRANSPORT`:

```sh
./bin/disto info --auto                    # btleplug (default)
DISTO_TRANSPORT=bluez ./bin/disto info --auto   # native BlueZ (Linux builds)
```

`DISTO_TRANSPORT=bluez` is useful because on Linux the BlueZ backend talks
D-Bus directly and needs no Rust; the measurement/protocol behavior is
identical.

Pairing is owned by the OS: bond the DISTO once (`bluetoothctl pair` on Linux,
the macOS pairing prompt / System Settings on macOS) before connecting. The
bridge links `libdisto_ble` with an rpath into
`native/disto_ble/target/release`, so it runs from the repository; for
distribution, bundle that shared library or build the `staticlib` variant.

On macOS, CoreBluetooth identifies devices by a per-Mac UUID instead of a MAC
address, and the terminal must be granted Bluetooth access:

```sh
make build
./bin/disto scan 8        # -> 83bfe968-...  DISTO X4 0740471
./bin/disto info --auto
./bin/disto measure --auto
```

See [docs/macos.md](docs/macos.md) for prerequisites, permissions,
troubleshooting and the bring-up checklist.

## CLI

```sh
# Hands-off: keep scanning, connect when the DISTO appears, reconnect on drop
bin/disto auto             # stream button presses / indications
bin/disto auto 2000        # also trigger every 2 s
bin/disto auto --trigger 2000

# Discover devices (5s default)
bin/disto scan
bin/disto scan 10

# Connect and print model / manufacturer / battery
bin/disto info AA:BB:CC:DD:EE:FF

# Disconnect and stop BlueZ from reconnecting (no address = cached address)
bin/disto disconnect
bin/disto disconnect AA:BB:CC:DD:EE:FF
bin/disto disconnect --auto

# Stream everything the device sends
bin/disto watch AA:BB:CC:DD:EE:FF
bin/disto watch AA:BB:CC:DD:EE:FF "raiseEvent 300"

# Send a trigger and wait for a full measurement
bin/disto trigger AA:BB:CC:DD:EE:FF
bin/disto trigger AA:BB:CC:DD:EE:FF "raiseEvent 11"

# Send arbitrary commands, print replies for 5s
bin/disto cmd AA:BB:CC:DD:EE:FF "getSoftwareVersion app" "raiseEvent 300"

# Local web UI: trigger button, live values, unit selector
bin/disto serve 8080

# Show the command catalogue recovered from the official SDK
bin/disto commands
bin/disto commands measure
bin/disto commands uuid

# Probe the firmware event space
bin/disto event ADDRESS 0
bin/disto probe-events ADDRESS 0 40
bin/disto probe-events ADDRESS 0 3 --watch --pause=1500
```

Distance display can be changed without touching the device:

```sh
bin/disto trigger --units=mm --precision=1
bin/disto auto 2000 --units=ft-in --precision=2
```

Units: `m`, `mm`, `cm`, `ft`, `in`, `ft-in`. Hardware accuracy is fixed
(±1 mm); `--precision` only controls display decimals.

`trigger`/`measure` send `raiseEvent 300` then `raiseEvent 10` and wait for a
measurement. Pass another event explicitly if your firmware differs.

One-shot commands (`info`, `read`, `cmd`, `trigger`, `event`, `probe-events`)
release the device when they finish: on BlueZ they clear the trusted flag so
`bluetoothd` does not reconnect behind your back. `watch`, `poll`, `auto` and
`serve` release on Ctrl-C. Use `disto disconnect` to free the DISTO for another
host without touching `bluetoothctl`.

## Library

`Disto::Session` is the recommended API. It hides the platform (BlueZ vs
CoreBluetooth), the identifier format (MAC vs CoreBluetooth UUID), the device
dialect (D-series letters vs X-series `raiseEvent`) and the packet layout
(4-byte scalar vs 20-byte packet).

```crystal
require "disto"

# Block form: connects, yields, and always releases the device afterwards
# (disconnect, and on BlueZ clear the trusted flag) even if the block raises.
Disto.open do |disto|
  puts disto.model                        # "X4-1"
  puts disto.profile                      # "X4-1 (modern protocol)"
  puts disto.battery                      # 87
  puts disto.measure.format               # "0.694 m · tilt -0.51°"
  puts disto.measure.tilt                 # -0.51 (degrees) or nil
  puts disto.measure.format(Disto::Formatter.new(Disto::Units::Millimetres, 1))
end

# Long-lived form: you own the lifetime.
disto = Disto.open                       # or Disto.open("83bfe968-...")
begin
  puts disto.measure.format
ensure
  disto.release                          # disconnect + stop auto-reconnect
end

# One shot
Disto.measure.format                     # "0.694 m · tilt -0.51°"

# Explicit identifier (a MAC on Linux, a CoreBluetooth UUID on macOS - both are
# opaque strings) and an escape hatch for units without a model name.
Disto.open("83bfe968-6118-b251-e489-8e06aca8f373")
Disto.open("AA:BB:CC:DD:EE:FF", family: Disto::Profile::Family::Legacy)
```

`release` is the "hand the device back" operation:

| Platform | `release` |
|----------|-----------|
| Linux (BlueZ) | disconnect and clear the trusted flag, so `bluetoothd` stops reconnecting |
| macOS / Windows | disconnect our GATT link; the OS owns the bond, so a system keyboard/HID bond can remain (see [docs/macos.md](docs/macos.md)) |

The CLI equivalent is `bin/disto disconnect [--auto] [ADDRESS]`.

Everything a device cannot do is `nil` or an explicit error, never a fake zero:

| Call | D-series (`legacy`) | X-series (`modern`) |
|------|--------------------|---------------------|
| `measure` | sends `g`, returns distance | sends `raiseEvent 10`, returns distance + tilt + direction |
| `reading.tilt` | `nil` | degrees |
| `laser(true)` | sends `o` | raises `Disto::Unsupported` |
| `profile.tilt?` / `.laser?` | query capability first | query capability first |

Streaming, until the device goes idle:

```crystal
Disto.open.tap do |disto|
  disto.stream(2.seconds) { |reading| puts reading.format }  # until 2 s idle
  disto.close
end
```

The raw layers stay available when you need them:

```crystal
transport = Disto::Transport.default      # BlueZ on Linux, btleplug elsewhere
client = Disto::Client.new(transport)     # event-level: every notification
client.connect("AA:BB:CC:DD:EE:FF")
client.trigger("raiseEvent 10", 15.seconds)
```

Lower-level pieces are usable on their own:

```crystal
# Pure decoding, no hardware needed
event = Disto::Protocol.decode(Disto::Protocol::DISTANCE, bytes)
event.try &.value

# Framing
Disto::Protocol::Command.frame("raiseEvent 300")   # => "raiseEvent 300\r\n"
```

## Auto-connect engine

`Disto::Auto` is the self-healing supervisor used by `bin/disto auto`. It uses
fibers and channels (Go-style): a supervisor fiber discovers/connects and
reconnects, an event fiber decodes notifications, and a command fiber
serializes triggers.

```crystal
auto = Disto::Auto.new(Disto::Transport::BlueZ.new)
auto.start

spawn do
  loop do
    m = auto.measurements.receive
    puts "#{m.distance.round(3)} m, tilt #{m.inclination_deg.round(2)}°"
  end
end

auto.trigger                # raiseEvent 10
sleep 5.seconds
auto.stop
```

Channels: `measurements`, `events`, `states`, `errors`.

Discovery is LE-only (`SetDiscoveryFilter`), powers the adapter if needed, and
prefers the last successful address cached in
`~/.config/disto/address`; if that address is not in the current scan it falls
back to the strongest device advertising `3ab10100…` or named `DISTO`/`LEICA`.
It retries forever while the app runs.

## Architecture

```text
src/disto/protocol.cr          pure: UUIDs, packets, decoding, commands
src/disto/transport.cr         Disto::Transport interface
src/disto/client.cr            high-level subscribe/measure/command logic
src/disto/auto.cr              fiber/channel supervisor: discover, reconnect, trigger
src/disto/format.cr            unit conversion + display precision
src/disto/commands.cr          command catalogue from the official SDK
src/disto/web.cr               local HTTP/SSE dashboard
src/disto/dbus.cr              small MIT libdbus binding (Linux)
src/disto/transport/bluez.cr   BlueZ GATT client over D-Bus
src/disto/transport/btleplug.cr     cross-platform transport over the C ABI
src/disto/transport/btleplug_ffi.cr Crystal binding for native/disto_ble
src/disto/device_dump.cr       parsing of native device snapshots
src/disto/transport/fake.cr    in-memory transport for specs
native/disto_ble/              Rust bridge exposing btleplug as a C ABI
src/disto/cli.cr               command-line front end
```

The BlueZ backend works by:

1. `GetManagedObjects` to find the adapter and devices.
2. `Adapter1.StartDiscovery` + polling for scans.
3. `Device1.Connect`, then polling for `GattCharacteristic1` objects.
4. `GattCharacteristic1.StartNotify` / `WriteValue` / `ReadValue`.
5. Reading `PropertiesChanged` signals for notification values.

### Adding a backend

Implement `Disto::Transport`:

```crystal
class Disto::Transport::CoreBluetooth < Disto::Transport
  def scan(duration, name_prefix = "DISTO") : Array(Device) ...
  def connect(address, timeout = 30.seconds) : Nil ...
  def disconnect : Nil ...
  def connected? : Bool ...
  def subscribe(uuid : String) : Nil ...
  def write(uuid : String, data : Bytes) : Nil ...
  def read(uuid : String, timeout = 7.5.seconds) : Bytes? ...
  def receive(timeout = 1.second) : Notification? ...
  def close : Nil ...
end
```

Then require it for the target platform in `src/disto.cr` and return it from
`Disto::CLI.new_transport`. On macOS, CoreBluetooth is an Objective-C API; on
Windows, WinRT Bluetooth LE is COM. Either is significantly more work than the
BlueZ path. A pragmatic alternative for those platforms is a tiny helper
process that owns BLE and exchanges JSON with the Crystal app, leaving all
device logic here.

## Licensing note

The D-Bus layer is a local, minimal `libdbus` binding so the project stays MIT.
The pure-Crystal `crystal-dbus-native` shard was deliberately avoided: it is
AGPL-3.0, which would change the license of this project.

## References

- Protocol decoded from the official Leica DISTO Transfer app and corroborated by
  public reverse-engineering work (D2/D2G/X3).
- The Rust [`disto`](https://docs.rs/disto) crate documents the same GATT
  profile and is a useful cross-check.

## Contributing

1. Fork it (<https://github.com/dsisnero/disto/fork>)
2. Create your feature branch (`git checkout -b my-new-feature`)
3. Commit your changes (`git commit -am 'Add some feature'`)
4. Push to the branch (`git push origin my-new-feature`)
5. Create a new Pull Request

## Contributors

- [Dominic Sisneros](https://github.com/dsisnero) - creator and maintainer
