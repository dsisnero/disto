# Development

## Prerequisites

- Crystal `>= 1.22.3`
- Rust/cargo `>= 1.75` for `make build` (the default binary uses the btleplug
  bridge). `make build-bluez` avoids this on Linux.
- Linux with BlueZ (`bluetoothd`) and the system D-Bus, **or** macOS with the
  Xcode Command Line Tools (see [macos.md](macos.md))
- Linux only: `libdbus-1.so.3` at runtime and `libdbus-1-dev` to build the
  bridge (`pkg-config --modversion dbus-1`). macOS needs no dbus at all.
- Optional diagnostics: `bluetoothctl`, `hcitool`, `gatttool`

## Build and test

```bash
shards install
make format
make lint
make test
make build          # -> bin/disto
make release        # -> bin/disto-release (--release, dynamic bridge)
make build-static   # -> bin/disto-static (--release + static bridge)
```

On macOS use `make build` (btleplug/CoreBluetooth); `make macos` is an alias.
`make build-static` produces the portable variant: it links
`libdisto_ble.a`, so there is no dylib or rpath to bundle.

Fully static binaries (`--static`) are Linux-only: macOS has no static libc
(`ld: library 'crt0.o' not found`), and Crystal's `--static` needs musl or
glibc-static on Linux.

## Public API

`Disto::Session` (and the `Disto.open` shorthand) is the supported entry point.
Everything that differs between platforms and models is resolved inside it:

```crystal
require "disto"

# Block form: connects, yields, always releases in an ensure block.
Disto.open do |disto|              # discovers the nearest DISTO
  disto.model                      # "X4-1" (or nil)
  disto.profile                    # Disto::Profile, dialect + capabilities
  disto.battery                    # UInt8?
  disto.measure.format             # "0.694 m · tilt -0.51°"
  disto.stream(2.seconds) { |r| puts r.format }
end                                # released: GATT link dropped

# Long-lived form: the caller owns the lifetime.
disto = Disto.open
begin
  puts disto.measure.format
ensure
  disto.release
end
```

`release` (`Session#release` / `Client#release`) disconnects and asks the
platform to stop reconnecting: on BlueZ it clears the trusted flag, on
macOS/Windows it drops our GATT link while the OS bond (a possible HID
keyboard link) stays. The CLI equivalent is `bin/disto disconnect`.

Rules for changes in this area:

- Model differences go in `Disto::Profile` (a table, not `if model == ...`).
- Packet differences go in `Disto::Reading.from_event`.
- Platform differences go behind `Disto::Transport` (`Transport.default`
  picks the backend).
- Capabilities a device lacks must surface as `nil` or `Disto::Unsupported`,
  never as a fabricated zero.

See `examples/measure.cr` (`make example`) for the same code running against
hardware.

## Device setup

1. Power on the DISTO and ensure the Bluetooth icon is shown.

2. Pair/bond once so the link is encrypted:

   ```bash
   bluetoothctl pair <address>
   hcitool con          # must show AUTH ENCRYPT
   ```

3. App mode starts with `raiseEvent 300`; measurements are triggered with
   `raiseEvent 10` (also `11`/`12`).

4. The DISTO advertises only when it is not connected to another central
   (close the phone app).

5. Low battery drops the link; use fresh alkaline AAs.

macOS has no `bluetoothctl`; run `bin/disto info --auto` once and
accept the system pairing prompt instead of steps 2–3, then trigger as usual.
See [macos.md](macos.md).

### Keyboard-mode fallback

If app mode is unavailable, the X4-1 can type measurements as a Classic HID
keyboard. Enable **Autosend** and **Termination = ENTER** on the device, install
`contrib/99-disto-hid.rules`, and run `bin/disto hid`. This path needs read
access to the input event device. See [LEICA.md](../LEICA.md).

## Firmware

Firmware updates are only supported through the official **Leica DISTO Plan**
mobile app. Never flash firmware from this repository. After an update, re-pair
and re-verify:

```bash
bin/disto cmd <address> "getSoftwareVersion app"
bin/disto trigger <address>
```

## Project structure

```text
src/disto/protocol.cr        pure protocol decoding and commands
src/disto/format.cr          unit/precision formatting
src/disto/profile.cr         model -> dialect + capabilities (pure)
src/disto/reading.cr         normalized measurement (pure)
src/disto/session.cr         public API: Disto.open / Disto::Session
src/disto/transport.cr       transport interface + Transport.default
src/disto/transport/bluez.cr Linux BlueZ backend
src/disto/transport/btleplug.cr    cross-platform backend (btleplug)
src/disto/transport/btleplug_ffi.cr C ABI bindings for native/disto_ble
src/disto/device_dump.cr     native device snapshot parser
src/disto/dbus.cr            local libdbus binding
src/disto/client.cr          event-level client
src/disto/auto.cr            fiber/channel supervisor
src/disto/hid.cr             keyboard-mode reader (fallback)
src/disto/commands.cr        SDK command catalogue
src/disto/web.cr             local web UI
src/disto/cli.cr             CLI
src/cli.cr                   executable entry point
native/disto_ble/            Rust bridge: btleplug -> blocking C ABI
examples/measure.cr          public-API example (make example)
spec/                        pure + fake-transport specs
```

## Cross-platform transport (btleplug)

`Disto::Transport::Btleplug` calls `native/disto_ble`, a small Rust crate that
exposes the BSD-3 licensed [btleplug](https://github.com/deviceplug/btleplug)
crate as a blocking C ABI (`native/disto_ble/include/disto_ble.h`). btleplug
covers Linux/BlueZ, macOS/CoreBluetooth and Windows/WinRT.

```bash
sudo apt install libdbus-1-dev   # Linux build dependency only
make build                       # native bridge + bin/disto (btleplug default)
./bin/disto scan 10              # btleplug over BlueZ
DISTO_TRANSPORT=bluez ./bin/disto scan 10   # native BlueZ backend
make build-bluez                 # BlueZ-only binary, no Rust required
```

The bridge owns a Tokio runtime and one notification reader task per channel;
Crystal only makes blocking calls and never executes on a Rust thread.

btleplug is the default transport on every platform; the native BlueZ backend
remains available (and is the only option in a `make build-bluez` binary)
because it needs no native library.

Verified on Linux with the X4-1 (firmware 1.2.1.49): scan, GATT discovery,
`info`, `cmd`, `watch`, `auto` and `trigger` all behave like the BlueZ
transport (`010d` indications decode to the same measurements).

Verified on macOS 27.0.1 (arm64) with the same X4-1: `scan`, `info`, `probe`,
`measure`/`trigger`, `watch` and `auto`. Two macOS differences matter:

- CoreBluetooth hides MAC addresses; devices are keyed by a per-Mac UUID, so
  `scan` prints `83bfe968-…` instead of `AA:BB:CC:…`. The value is stable on
  that machine only.
- Bluetooth access is a per-application privacy prompt. The permission belongs
  to the terminal that launched the binary, not to `bin/disto`.

Pairing is owned by the OS; bond once with `bluetoothctl pair` (Linux) or the
system pairing prompt (macOS) before connecting. Windows/WinRT is untested.
See [macos.md](macos.md) for the full macOS walkthrough.

## Adding a transport

Implement `Disto::Transport` (`scan`, `connect`, `disconnect`, `connected?`,
`subscribe`, `write`, `read`, `receive`, `close`, optional `bonded?`/`pair`) and
select it in `Disto::CLI.new_transport`. Do not leak platform types into
`Protocol`, `Client`, `Auto`, or the formatters.

## Reference material

- [Leica device/protocol notes](../LEICA.md)
- [macOS setup](macos.md)
- [Architecture](architecture.md)
- [Testing](testing.md)
