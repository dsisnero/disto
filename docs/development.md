# Development

## Prerequisites

- Crystal `>= 1.22.3`
- Linux with BlueZ (`bluetoothd`) and the system D-Bus
- `libdbus-1.so.3` (pulled in by BlueZ; `libdbus-1-3` on Debian/Ubuntu)
- Optional diagnostics: `bluetoothctl`, `hcitool`, `gatttool`

The binding links the runtime soname directly, so `libdbus-1-dev` is not
required to build.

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
src/disto/dbus.cr            local libdbus binding
src/disto/client.cr          high-level client
src/disto/auto.cr            fiber/channel supervisor
src/disto/hid.cr             keyboard-mode reader (fallback)
src/disto/commands.cr        SDK command catalogue
src/disto/web.cr             local web UI
src/disto/cli.cr             CLI
src/cli.cr                   executable entry point
spec/                        pure + fake-transport specs
```

## ALLBlue transport (prototype)

`Disto::Transport::Allblue` binds the MIT-licensed
[ALLBlue](https://github.com/fewensa/allblue) C11 ABI, which covers BLE on
Windows, macOS, Linux, iOS and Android. A small C shim
(`shims/allblue_shim.c`) owns discovery callbacks so Crystal never executes on
an allblue driver thread.

```bash
make allblue          # fetch liballblue 0.2.10 + build the shim
make build-allblue    # -> bin/disto-allblue
DISTO_TRANSPORT=allblue ./bin/disto-allblue scan 10
```

Status on the tested Linux/X4 setup (allblue 0.2.10):

- **scan works** and finds the DISTO with its service UUIDs.
- `open_ble` returns `In Progress` for the DISTO even when it is advertising;
  this is the access/pairing path, not the scan path. BlueZ remains the
  working Linux transport.
- Pairing/bonding is left to the OS; allblue does not expose a simple pairing
  API. The next step is its `allblue_request_access`/pairing-dialog API or an
  upstream fix; macOS/Windows need separate testing.

## Adding a transport

Implement `Disto::Transport` (`scan`, `connect`, `disconnect`, `connected?`,
`subscribe`, `write`, `read`, `receive`, `close`, optional `bonded?`/`pair`) and
select it in `Disto::CLI.new_transport`. Do not leak platform types into
`Protocol`, `Client`, `Auto`, or the formatters.

## Reference material

- [Leica device/protocol notes](../LEICA.md)
- [Architecture](architecture.md)
- [Testing](testing.md)
