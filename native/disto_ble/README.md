# disto_ble

A small Rust bridge that exposes [btleplug](https://github.com/deviceplug/btleplug)
as a blocking C ABI for the Crystal client in this repository.

btleplug covers Linux (BlueZ), macOS (CoreBluetooth) and Windows (WinRT), which
is what makes `Disto::Transport::Btleplug` portable while all protocol and
client logic stays in Crystal.

## Build

```sh
cargo build --release
# or, from the repository root:
make native
```

Output: `target/release/libdisto_ble.so` (Linux), `.dylib` (macOS) or `.dll`
(Windows), plus a `staticlib` archive.

Linux needs `libdbus-1-dev` at build time (`pkg-config --modversion dbus-1`).

## Design

- One private multi-thread Tokio runtime owns every BLE future.
- `disto_ble_connect` connects, discovers GATT and starts a task that drains
  `Peripheral::notifications` into a `std::sync::mpsc` queue.
- The C ABI is blocking: `disto_ble_next_notification` waits on that queue and
  control calls `block_on` the runtime.
- Crystal never sees a Rust thread and never calls back into the library, so
  there is no FFI re-entrancy.

## ABI

The authoritative header is [`include/disto_ble.h`](include/disto_ble.h);
`disto_ble_abi_version()` must return `DISTO_BLE_ABI_VERSION` (currently `1`).
Status codes are negative, `0` is success.
