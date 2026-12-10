# Development

## Prerequisites

- Crystal `>= 1.22.3`
- Linux with BlueZ (`bluetoothd`) and the system D-Bus
- `libdbus-1.so.3` (pulled in by BlueZ; `libdbus-1-3` on Debian/Ubuntu)
- Optional diagnostics: `bluetoothctl`, `hcitool`, `gatttool`
- Optional cross-platform transport: Rust/cargo and `libdbus-1-dev` (only for
  `make native`; the BlueZ binary links the runtime soname directly and does
  not need the `-dev` package)

## Build and test

```bash
shards install
make format
make lint
make test
make build          # -> bin/disto
```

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
src/disto/transport.cr       transport interface
src/disto/transport/bluez.cr Linux BlueZ backend
src/disto/transport/btleplug.cr    cross-platform backend (btleplug)
src/disto/transport/btleplug_ffi.cr C ABI bindings for native/disto_ble
src/disto/device_dump.cr     native device snapshot parser
src/disto/dbus.cr            local libdbus binding
src/disto/client.cr          high-level client
src/disto/auto.cr            fiber/channel supervisor
src/disto/hid.cr             keyboard-mode reader (fallback)
src/disto/commands.cr        SDK command catalogue
src/disto/web.cr             local web UI
src/disto/cli.cr             CLI
src/cli.cr                   executable entry point
native/disto_ble/            Rust bridge: btleplug -> blocking C ABI
spec/                        pure + fake-transport specs
```

## Cross-platform transport (btleplug)

`Disto::Transport::Btleplug` calls `native/disto_ble`, a small Rust crate that
exposes the BSD-3 licensed [btleplug](https://github.com/deviceplug/btleplug)
crate as a blocking C ABI (`native/disto_ble/include/disto_ble.h`). btleplug
covers Linux/BlueZ, macOS/CoreBluetooth and Windows/WinRT.

```bash
sudo apt install libdbus-1-dev   # Linux build dependency only
make native                      # cargo build --release
make build-btleplug              # -> bin/disto-btleplug
DISTO_TRANSPORT=btleplug ./bin/disto-btleplug scan 10
```

The bridge owns a Tokio runtime and one notification reader task per channel;
Crystal only makes blocking calls and never executes on a Rust thread.

Verified on Linux with the X4-1 (firmware 1.2.1.49): scan, GATT discovery,
`info`, `cmd`, `watch`, `auto` and `trigger` all behave like the BlueZ
transport (`010d` indications decode to the same measurements). Pairing is
owned by the OS; bond once with `bluetoothctl pair` (Linux) or system settings
(macOS/Windows) before connecting. macOS and Windows are untested.

## Adding a transport

Implement `Disto::Transport` (`scan`, `connect`, `disconnect`, `connected?`,
`subscribe`, `write`, `read`, `receive`, `close`, optional `bonded?`/`pair`) and
select it in `Disto::CLI.new_transport`. Do not leak platform types into
`Protocol`, `Client`, `Auto`, or the formatters.

## Reference material

- [Leica device/protocol notes](../LEICA.md)
- [Architecture](architecture.md)
- [Testing](testing.md)
