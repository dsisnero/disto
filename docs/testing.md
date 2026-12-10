# Testing

## Gates

```bash
make lint    # format check + ameba src spec
make test    # crystal spec
make build   # shards build
```

All three must pass before a commit. Specs are excluded from Ameba but still
formatted.

When the native bridge or the btleplug transport changes, also run:

```bash
make lint-native      # cargo fmt --check
make test-btleplug    # crystal spec -Dbtleplug
make build-btleplug   # -> bin/disto-btleplug
```

These need Rust/cargo and `libdbus-1-dev` on Linux; the default gates do not.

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

Repeat the same flow through the cross-platform bridge:

```bash
make native
make build-btleplug
DISTO_TRANSPORT=btleplug ./bin/disto-btleplug scan 10
DISTO_TRANSPORT=btleplug ./bin/disto-btleplug info --auto
DISTO_TRANSPORT=btleplug ./bin/disto-btleplug cmd <address> \
  "getSoftwareVersion app"
```

The X4 can suppress a `010d` packet when the reading is unchanged; move the
device to a different target if `trigger` reports no measurement.

## Adding tests

- Prefer a pure spec for decoding/formatting changes.
- Use `Fake` for client/auto behavior; never require real hardware in CI.
- Record new captured packets and firmware versions in the spec comments and
  `LEICA.md`.
