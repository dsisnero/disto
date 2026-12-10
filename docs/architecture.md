# Architecture

`disto` is split into a pure protocol layer, a platform transport seam, a
device-neutral session API, a fiber-based supervisor, and presentation layers
(CLI and local web UI).

## Layers

| File | Responsibility |
|------|----------------|
| `src/disto/protocol.cr` | UUIDs, characteristic map, packet decoding, unit codes, command framing. No Bluetooth dependency. |
| `src/disto/format.cr` | Unit conversion and display precision (`m`, `mm`, `cm`, `ft`, `in`, `ft-in`). |
| `src/disto/profile.cr` | **Device dialect**: model -> D-series letters vs X-series `raiseEvent`, which characteristics to subscribe, CRLF rules, capabilities. Pure. |
| `src/disto/reading.cr` | **Normalized measurement**: one `Reading` for both the 4-byte scalar and the 20-byte packet; absent fields are `nil`. Pure. |
| `src/disto/session.cr` | **Public API**: `Disto::Session` / `Disto.open` — picks transport, discovers or connects, identifies, measures, streams, laser. |
| `src/disto/transport.cr` | Abstract `Disto::Transport`, plus `Transport.default` (platform/flag selection). |
| `src/disto/client.cr` | Event-level connect/subscribe/startup, typed reads, `trigger`, `next_event`. |
| `src/disto/auto.cr` | `Disto::Auto`: discovery/reconnect supervisor, event and command fibers, channels. |
| `src/disto/dbus.cr` | Minimal MIT `libdbus` binding: connection, method calls, signal receive, value tree. |
| `src/disto/transport/bluez.cr` | BlueZ GATT client over D-Bus; LE discovery filter, bonding, notification pump. |
| `src/disto/transport/btleplug.cr` | Cross-platform BLE transport over the `disto_ble` C ABI (btleplug). |
| `src/disto/transport/btleplug_ffi.cr` | Crystal bindings to `disto_ble` (`native/disto_ble`). |
| `src/disto/device_dump.cr` | Pure parser for the tab-separated device snapshots native transports return. |
| `native/disto_ble/` | Rust bridge: btleplug -> blocking C ABI, Tokio runtime, notification queue. |
| `src/disto/transport/fake.cr` | In-memory transport for specs. |
| `src/disto/hid.cr` | Optional Classic-HID keyboard-mode reader for the X4-1. |
| `src/disto/commands.cr` | Command catalogue recovered from the official DISTO Plan SDK. |
| `src/disto/web.cr` | Local HTTP dashboard: SSE stream + trigger button. |
| `src/disto/cli.cr` | `disto` command dispatcher and formatting. |

## Data flow

Session (public API):

```text
Disto.open ──► Transport.default ──► connect ──► read MODEL_NAME
                                                        │
                              Profile.for_model ◄───────┘
                                        │
              subscribe + startup per dialect
                                        │
    notifications ──► Protocol.decode ──► Reading ──► Formatter ──► caller
```

Event-level layers:

```text
BLE ──► Transport ──► Protocol.decode ──► Event
                              │
              BasicMeasurement┴─► Formatter ──► CLI / web
```

1. `Transport.default` uses the btleplug bridge, which `make build` always
   compiles in (Linux/BlueZ, macOS/CoreBluetooth, Windows/WinRT); a
   `make build-bluez` binary uses the in-process BlueZ backend instead.
   `DISTO_TRANSPORT` overrides either way. Identifiers and packets are opaque
   strings/bytes above this seam.
2. `Session` reads `010c` to resolve a `Profile`, then subscribes to the
   characteristics and sends the startup commands that dialect expects.
3. `Profile` decides measurement characteristic (`0101` vs `010d`), command
   channel (`0109` vs `0120` with `0109` fallback), framing (bare ASCII vs
   CRLF) and capabilities (laser, tilt, direction).
4. `Protocol.decode` maps notifications to typed events; `Reading.from_event`
   normalizes them so callers see one shape regardless of model.
5. `Auto` (raw layer) discovers by service UUID / name, connects, subscribes
   and publishes deduplicated measurements on channels.

## Concurrency

`Disto::Auto` is Go-style but fiber-based:

- **supervisor** — scan → bond/pair → connect → startup → run events; on loss,
  disconnect, back off and rescan.
- **event** — reads notifications, decodes, publishes `events` and
  `measurements`; checks `Device1.Connected` every 3 s.
- **command** — serializes trigger writes; no-op trigger while disconnected.
- **channels** — `measurements`, `events`, `states`, `errors`; non-blocking
  sends drop rather than stall the supervisor.

The BlueZ receive path never blocks for a full timeout: it polls
`connection_pop_message` with a zero timeout and sleeps between polls, so other
fibers can run. The btleplug path likewise calls the native queue with 20 ms
slices and yields between them, so one fiber never parks a scheduler thread.

## Platform seam

`Disto::Transport` is the only place platform BLE APIs appear. macOS
(CoreBluetooth), Linux (BlueZ) and Windows (WinRT) all go through the btleplug
bridge, which is the default; the in-process BlueZ/D-Bus backend remains as an
opt-in that needs no native library. `Disto::Transport.default` is the single
factory, overridable with `DISTO_TRANSPORT`.

## Device seam

`Disto::Profile` is the only place model differences appear. It is resolved
from the `MODEL_NAME` characteristic and answers four questions:

1. which characteristic carries measurements (`0101` scalar vs `010d` packet);
2. which characteristic accepts commands (`0109` vs `0120`, with fallback);
3. how commands are framed (bare ASCII vs CRLF) and worded (`g` vs
   `raiseEvent 10`);
4. which capabilities exist (remote laser, tilt, direction).

Callers never branch on the model; they ask `session.profile` or call the
method and handle `Disto::Unsupported`. Adding a new model family means editing
one table, not every call site.

## Device protocol

See [LEICA.md](../LEICA.md) for UUIDs, packet layout, verified commands, and
firmware notes.
