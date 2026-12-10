# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and this project uses
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- Cross-platform BLE transport (`Disto::Transport::Btleplug`) over a Rust
  bridge (`native/disto_ble`) exposing btleplug as a blocking C ABI. Verified
  on Linux/X4-1: scan, GATT discovery, `info`, `cmd`, `watch`, `auto` and
  `trigger`. macOS/Windows are untested; pairing is owned by the OS.
- `make native`, `make build-btleplug`, `make test-btleplug` and
  `make clean-native`; `DISTO_TRANSPORT=bluez` selects the BlueZ default.
- `Disto::DeviceDump`: pure parser for native device snapshots.
- `disto disconnect` (alias `release`): disconnect and clear BlueZ's trusted
  flag so the device is free for another host (`--auto` or the cached address
  when no address is given).
- One-shot CLI commands release the device when they exit; `watch`, `poll`,
  `auto` and `serve` quit and release on Ctrl-C.
- Replaces the earlier ALLBlue prototype, whose Linux GATT open never completed.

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
