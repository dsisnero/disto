# Testing

## Gates

```bash
make lint    # format check (src spec examples) + ameba src spec
make test    # crystal spec
make build   # native bridge + bin/disto
```

All three must pass before a commit. Specs are excluded from Ameba but still
formatted.

`make build` now requires Rust/cargo, because the default binary uses the
btleplug bridge. On a Linux host without Rust, `make build-bluez` builds the
BlueZ-only binary instead; then the default gates still cover the change.

When the native bridge changes, also run:

```bash
make lint-native      # cargo fmt --check
make test-btleplug    # crystal spec -Dbtleplug
```

These need `libdbus-1-dev` at build time on Linux.

## Test layers

### Pure protocol specs

`spec/disto/protocol_spec.cr` uses captured real packets:

- idle packet (`5.7458 m`, metres/radians unit codes)
- tilted packet (`2.672°`)
- UUID round-trips, command framing, short-payload rejection

No Bluetooth hardware is required.

### Formatter specs

`spec/disto/format_spec.cr` covers metres, millimetres, feet-inches and unit
parsing.

### HID parser specs

`spec/disto/hid_spec.cr` covers feet/inches/fractions and metric strings typed
by the keyboard-mode device.

### Client specs

`spec/disto/client_spec.cr` uses `Disto::Transport::Fake` to verify subscription
set, startup framing, command fallback and measurement decoding without
hardware.

### Profile specs

`spec/disto/profile_spec.cr` pins the model -> dialect mapping: X-series is
modern (`raiseEvent`, CRLF, `010d`), D-series is legacy (`g`/`gi`/`iv`/`o`/`p`
on `0109`, bare ASCII, `0101`), unknown models fall back to modern and never
claim laser control. It also pins which characteristics each dialect
subscribes to.

### Reading specs

`spec/disto/reading_spec.cr` normalizes both packet layouts from captured
bytes. It asserts the important "no fake zeros" rule: a legacy scalar reading
has `tilt == nil`, while a level X-series reading has `tilt == 0.0`.

### Session specs

`spec/disto/session_spec.cr` exercises the public API end to end against
`Disto::Transport::Fake`: model identification, per-dialect subscriptions and
startup commands, `measure`/`read_reading`, `stream`, laser support vs
`Disto::Unsupported`, discovery of the strongest device, and the forced-family
escape hatch.

### Native device-dump specs

`spec/disto/device_dump_spec.cr` parses the tab-separated snapshots returned by
`native/disto_ble` (name/service matching, missing RSSI, malformed lines). It is
pure and runs without the native library.

## Hardware smoke tests

With a bonded DISTO and app mode available:

```bash
bin/disto scan 10
bin/disto info <address>
bin/disto trigger <address>
bin/disto watch <address> "raiseEvent 10"
bin/disto auto 3000 --units=mm --precision=1
```

Expected: `trigger` prints a measurement and increments the packet counter;
`auto` discovers, connects, triggers, and formats the value.

Repeat the same flow over the native BlueZ backend to compare:

```bash
make build-bluez
./bin/disto-bluez scan 10
DISTO_TRANSPORT=bluez ./bin/disto info --auto   # same binary, other backend
DISTO_TRANSPORT=bluez ./bin/disto cmd <address> "getSoftwareVersion app"
```

The X4 can suppress a `010d` packet when the reading is unchanged; move the
device to a different target if `trigger` reports no measurement.

## Adding tests

- Prefer a pure spec for decoding/formatting changes.
- Use `Fake` for client/auto behavior; never require real hardware in CI.
- Record new captured packets and firmware versions in the spec comments and
  `LEICA.md`.
