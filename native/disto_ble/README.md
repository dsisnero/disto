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

Output: `target/release/libdisto_ble.dylib` (macOS), `.so` (Linux), `.dll`
(Windows), plus a `staticlib` archive.

On macOS `build.rs` pins the install name to `@rpath/libdisto_ble.dylib`; the
Crystal binary supplies the matching `-Wl,-rpath` into the cargo target
directory. Without that pin, macOS records cargo's `build/<hash>/out` staging
path, which changes on every dependency edit and breaks already-built binaries
after `make clean-native`.

The crate also emits `libdisto_ble.a` (`staticlib`). `make build-static` links
that archive instead: the Makefile copies it into
`target/static/` (a directory containing *only* the `.a`) so `-ldisto_ble` from
the `@[Link("disto_ble")]` annotation cannot resolve the dylib, then adds
`-framework CoreBluetooth -framework Foundation` (macOS) or `-ldbus-1`
(Linux). The result has no `libdisto_ble` runtime dependency.

Linux needs `libdbus-1-dev` at build time (`pkg-config --modversion dbus-1`).
macOS needs only the Xcode Command Line Tools (and Rust); CoreBluetooth comes
from the macOS SDK, no extra package.

## macOS: the device is already connected

macOS bonds the DISTO as a Bluetooth keyboard and keeps that link open, and a
connected peripheral stops advertising. `find_device` and `build_devices`
therefore also call `Central::retrieve_peripherals` (CoreBluetooth
`retrieveConnectedPeripheralsWithServices`) for the Leica and HID services, so
connect/scan work with the OS-held link. Other platforms return `NotSupported`,
which is ignored.

`examples/connected.rs` prints what the OS is connected to:

```sh
cargo run --release --example connected --manifest-path native/disto_ble/Cargo.toml
```

On macOS the calling application must be granted Bluetooth access (System
Settings → Privacy & Security → Bluetooth). The prompt names the host app
(Terminal, iTerm2, …), not the binary. An empty adapter list is reported as
`no Bluetooth adapter found: … allow this terminal …`.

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
