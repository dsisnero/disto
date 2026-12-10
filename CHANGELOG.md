# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and this project uses
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Changed

- **btleplug is the default transport on every platform.** `make build` now
  compiles the `-Dbtleplug` binary to `bin/disto` (Rust bridge, Linux/BlueZ,
  macOS/CoreBluetooth, Windows/WinRT), so there is one binary and one CLI for
  all platforms. `bin/disto-btleplug` remains as a copy for older scripts.
- `make build-bluez` builds a BlueZ-only `bin/disto-bluez` for Linux hosts
  without Rust; `DISTO_TRANSPORT=bluez` still forces the native backend inside
  a btleplug build.
- `make lint`/`make format` now cover `examples/` too.
- `make release` (`--release`, dynamic bridge) and `make build-static`
  (`--release` + the Rust `staticlib` linked in) produce `bin/disto-release`
  and `bin/disto-static`. The static-bridge binary has no `libdisto_ble`
  dependency and runs without the cargo target directory; verified by running
  it from `/tmp`.
- Note: `crystal build --static` (fully static) is Linux-only — macOS has no
  static libc (`ld: library 'crt0.o' not found`).

### Added

- **Device-neutral public API**: `Disto.open` / `Disto::Session`. Callers no
  longer see the transport (BlueZ vs CoreBluetooth), the identifier format
  (MAC vs UUID), the command dialect or the packet layout.
  - `Disto::Profile` maps a model to its dialect: D-series (`g`/`gi`/`iv`/`o`/`p`
    on `0109`, bare ASCII, scalar `0101`) vs X-series (`raiseEvent` on `0120`,
    CRLF, 20-byte `010d`), plus capabilities (`laser?`, `tilt?`, `direction?`).
    Unknown models fall back to the modern dialect; `--family legacy` /
    `family:` forces the D-series path for units without a model name.
  - `Disto::Reading` normalizes both packet layouts: distance always in metres,
    tilt/direction in degrees or `nil` (never a fake zero), raw unit code kept.
  - `Disto::Session` adds `measure`, `measure?`, `reading`, `read_reading`,
    `stream`, `laser`, `send`, `model`, `battery`, `manufacturer`,
    `subscribed`; `laser` raises `Disto::Unsupported` where hardware has none.
  - Block form `Disto.open { |session| ... }` / `Disto::Session.open { }`:
    connects, yields, and **always releases in an `ensure` block** (also when
    the block raises), so the CLI and scripts never leave the DISTO connected.
  - `Disto::Session#release`: disconnect plus platform release (BlueZ clears
    the trusted flag; macOS/Windows drop the GATT link, the OS bond stays).
  - `Disto::Transport.default` is the single transport factory
    (`DISTO_TRANSPORT` still overrides).
  - `examples/measure.cr` + `make example`.
- **macOS support verified** (macOS 27.0.1, arm64, DISTO X4-1).
  `scan`, `info`, `probe`, `measure`/`trigger`, `watch` and `auto` work through
  CoreBluetooth, including when macOS holds the device as a bonded HID
  keyboard. New guide: [docs/macos.md](docs/macos.md) — toolchain install
  (Command Line Tools, Crystal, Rust), the per-terminal Bluetooth permission
  prompt, OS-owned pairing, CoreBluetooth UUID identifiers and troubleshooting.
- `make macos` (alias of `make build`) for the macOS path.
- `info` warns when the reported battery is below 10 %; the X4-1 drops the BLE
  link within seconds at 3 %.
- CLI scan/auto-discovery failures now explain macOS Bluetooth permissions and
  the UUID-instead-of-MAC identifier, and point Linux users at `bluetoothctl`.
- Empty-adapter errors from the bridge spell out the macOS permission fix.
- Cross-platform BLE transport (`Disto::Transport::Btleplug`) over a Rust
  bridge (`native/disto_ble`) exposing btleplug as a blocking C ABI. Verified
  on Linux/X4-1: scan, GATT discovery, `info`, `cmd`, `watch`, `auto` and
  `trigger`. Windows is untested; pairing is owned by the OS.
- `make native`, `make test-btleplug` and `make clean-native`;
  `DISTO_TRANSPORT=bluez` selects the native BlueZ backend.
- `Disto::DeviceDump`: pure parser for native device snapshots.
- `disto disconnect` (alias `release`): disconnect and clear BlueZ's trusted
  flag so the device is free for another host (`--auto` or the cached address
  when no address is given).
- One-shot CLI commands release the device when they exit; `watch`, `poll`,
  `auto` and `serve` quit and release on Ctrl-C.
- Replaces the earlier ALLBlue prototype, whose Linux GATT open never completed.

### Fixed

- **macOS: attach to the OS-held HID link.** macOS bonds the DISTO as a
  Bluetooth keyboard and keeps that connection open, so the device never
  advertises and `scan`/`connect` could not find it. The bridge now also calls
  CoreBluetooth `retrieveConnectedPeripheralsWithServices` for the Leica and
  HID services.
- **Startup order.** `raiseEvent 300` (app/base mode) must precede
  `raiseEvent 100` (enable reporting); the previous order left the measurement
  stream off on newer X-series firmware.
- **Subscribe `0121` before commanding.** Without a subscriber on the
  command-reply characteristic the device acknowledges silently and emits no
  measurements.
- **Dropped first trigger.** `Session#start` waits 400 ms after startup and
  `Session#measure?` re-arms and retries instead of failing on the first shot.
- **Unstable dylib install name.** `native/disto_ble/build.rs` pins
  `@rpath/libdisto_ble.dylib`; previously macOS recorded cargo's
  `build/<hash>/out` staging path, so a rebuilt library was silently ignored
  (or a stale copy loaded) and `make clean-native` broke the next build.
- Auto-discovery picked the **weakest** DISTO: `Transport#find` and
  `Disto::Auto#find_device` sorted RSSI ascending even though RSSI is negative
  dBm. Both now take the strongest signal.
- `make build-btleplug` created no `bin/` directory, so a fresh checkout failed
  with `ld: open() failed ... bin/disto-btleplug`.
- Ameba `Style/RedundantBegin` failures in `Disto::Client` (baseline lint was
  red).
- `crystal run examples/measure.cr` without `-Dbtleplug` now prints the flags
  to use (or `make example`) instead of raising an unhandled exception.

## [0.1.0] - 2026-12-09

### Added

- Pure Crystal Leica DISTO BLE protocol: service/characteristic UUIDs, packet
  decoding, unit codes, event names and command framing.
- Linux BlueZ GATT transport over D-Bus with an in-repo MIT `libdbus` binding.
- Verified X4-1 app mode: bond, `raiseEvent 100` (enable), `raiseEvent 300`
  (base mode), `raiseEvent 10/11/12` (trigger), measurements on `010d`.
- `Disto::Client` and the fiber/channel `Disto::Auto` supervisor: discovery,
  pairing fallback, reconnect with backoff, duplicate suppression, liveness.
- CLI: `scan`, `info`, `trigger`, `measure`, `watch`, `cmd`, `event`,
  `probe-events`, `auto`, `serve`, `commands`, `hid`.
- Unit/precision formatter (`m`, `mm`, `cm`, `ft`, `in`, `ft-in`).
- Local web dashboard with SSE live measurements, trigger button and unit
  selectors.
- Classic-HID keyboard-mode fallback (`disto hid`) with a dedicated udev rule.
- Command catalogue from the official DISTO Plan SDK, the probed `raiseEvent`
  space, the COM_EVENT enum and the SDK UUID list.
- Project docs (`README`, `docs/*`, `LEICA.md`), agent entrypoint, Makefile,
  Ameba and rumdl configuration.

### Fixed

- BlueZ advertised services use `UUIDs`, not `ServiceUUIDs`.
- `watch` loops forever instead of exiting after the first idle second.
- Auto mode no longer queues triggers while disconnected and suppresses
  duplicate measurement packets.
- HID reader finds the DISTO keyboard without a brittle sysfs glob.

### Notes

- Device behavior was verified against a DISTO X4-1; firmware `1.2.1.49` was
  observed during development. Re-check with
  `bin/disto cmd <address> "getSoftwareVersion app"` after firmware updates.
- macOS and Windows transports are not implemented yet; iOS is not a Crystal
  target.
