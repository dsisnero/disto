# Testing

## Gates

```bash
make lint    # format check + ameba src spec
make test    # crystal spec
make build   # shards build
```

All three must pass before a commit. Specs are excluded from Ameba but still
formatted.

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

## Adding tests

- Prefer a pure spec for decoding/formatting changes.
- Use `Fake` for client/auto behavior; never require real hardware in CI.
- Record new captured packets and firmware versions in the spec comments and
  `LEICA.md`.
