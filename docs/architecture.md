# Architecture

`disto` is split into a pure protocol layer, a platform transport seam, a
high-level client, a fiber-based supervisor, and presentation layers (CLI and
local web UI).

## Layers

| File | Responsibility |
|------|----------------|
| `src/disto/protocol.cr` | UUIDs, characteristic map, packet decoding, unit codes, command framing. No Bluetooth dependency. |
| `src/disto/format.cr` | Unit conversion and display precision (`m`, `mm`, `cm`, `ft`, `in`, `ft-in`). |
| `src/disto/transport.cr` | Abstract `Disto::Transport`: scan, connect, subscribe, read/write, receive, close, optional bond/pair. |
| `src/disto/client.cr` | Connect/subscribe/startup, typed reads, `trigger`, `measurement`, `next_event`. |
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

```text
BLE ──► BlueZ ──► Protocol.decode ──► Event
                              │
              BasicMeasurement┴─► Formatter ──► CLI / web
```

1. `Auto` discovers a device by service UUID / name (LE-only scan) and connects.
2. `Client` subscribes to the measurement characteristics and sends the
   app-mode startup sequence (`getSoftwareVersion app`, `raiseEvent 300`).
3. `BlueZ#receive` polls the D-Bus queue non-blockingly and yields;
   `Btleplug#receive` blocks in 20 ms slices on a native notification queue.
4. `Protocol.decode` maps `010d` to `BasicMeasurement` and ASCII channels
   (`0121`/`0122`) to strings.
5. Measurements are deduplicated and published on a channel.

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
(CoreBluetooth) and Windows (WinRT) backends implement the same interface; the
protocol, client, formatter, auto engine, CLI and web UI remain unchanged.

## Device protocol

See [LEICA.md](../LEICA.md) for UUIDs, packet layout, verified commands, and
firmware notes.
