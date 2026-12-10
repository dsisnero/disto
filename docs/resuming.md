# Resuming Work

This is the first thing to read in a new session. It takes a few minutes to get
back to a known-good state.

## Where we are

- **Current focus:** one binary for every platform, and a device-neutral public
  API. `make build` compiles the btleplug bridge and uses it by default
  (Linux/BlueZ, macOS/CoreBluetooth, Windows/WinRT); `make build-bluez` keeps a
  Rust-free BlueZ path. `Disto.open` / `Disto::Session` hide the transport,
  identifier format (MAC vs UUID), device dialect (`Disto::Profile`) and packet
  layout (`Disto::Reading`). `Disto.open { |disto| ... }` always releases the
  device in an `ensure` block, and `Session#release` / `bin/disto disconnect`
  hand it back explicitly. Hardware-verified on macOS 27.0.1 arm64 with the
  X4-1 unit: `scan`, `info`, `probe`, `measure`, `stream`, `disconnect` and
  `make example`.
- **Next up:**
  1. Re-verify on Linux: `make lint test build` plus `bin/disto scan`/`info`
     (btleplug over BlueZ) and the same through `DISTO_TRANSPORT=bluez`. The
     Linux path was last exercised before the session API and default switch.
  2. Test the legacy (D-series) dialect on real hardware. It is currently
     implemented from FablabPPR/leica-disto-transfer (`g`/`gi`/`iv`/`o`/`p`,
     bare ASCII on `0109`) and only covered by fake-transport specs.
  3. Identify the effects of accepted `raiseEvent 0–3` and `14–29` (laser on/off,
     tracking, keys?) and add named commands. `raiseEvent 13` drops the link.
     The SDK names only 10/100/200/300; the newer event UUIDs `0130`/`0131`
     (`DS_KEY_EVENT`/`DS_GENERAL_EVENTS`) are not exposed by this unit.
     `d2relay` shows X3 needs `raiseEvent 100` to enable reporting, uses `10`
     to measure, and treats `12` as harmful; X4 accepts `11`/`12` and rejects
     the X3 keepalive `400`. Remote laser control is still unresolved for the
     X-series (only the D-series `o`/`p` letters are documented).
  4. Move `Disto::Auto` and the web UI onto `Disto::Session` so `auto`/`serve`
     also get dialect detection without duplicating startup logic.
  5. Broadcast measurements to multiple web/SSE clients instead of competing
     consumers.
  6. Test `Disto::Transport::Btleplug` on Windows (WinRT): `make native &&
     make build`, then `scan`/`info`.
  7. Package the btleplug build. `make build-static` already links
     `libdisto_ble.a` (verified on macOS: `bin/disto-static` runs from `/tmp`
     with no rpath), so what remains is choosing a shipping layout (single
     static-bridge binary vs. bundled dylib) and, on Linux, checking the
     `-ldbus-1`/static-libc combination. Note `crystal build --static` is
     Linux-only (macOS has no static libc).
- **Known good state:** `make lint`, `make test` (81 examples), `make build`
  (btleplug default), `make native`, `make test-btleplug`, `make macos` and
  `make example` pass on macOS 27.0.1 (arm64) after `make clean-native`; the
  Linux gates last passed before the session-API change and the btleplug
  default switch, so re-run them.
- **Device notes:** the unit is a DISTO X4-1. Its latest firmware exposes only
  the X3 GATT table (`010c`, `010d`, `010f`, `0110`–`0112`, `0120`–`0122`; no
  `0101`–`0109`), and its `010c` string has been observed as both `X4-1` and
  `X3-1` on the same unit — classify by dialect, not by model string. It needs
  the OS bond on macOS (which also keeps a HID link open — the bridge attaches
  to it) and `AUTH ENCRYPT` on Linux. Commands are ASCII + CRLF on `0120`,
  replies on `0121`/`0122`, measurements on `010d`. Subscribe `0121` *before*
  writing, put the unit in app mode (`300`) *before* enabling reporting
  (`100`). See `LEICA.md`.

## 1. Read state

Read, in order, only what the task needs:

1. `README.md` — what the project is and how to use it.
2. `LEICA.md` — verified device/protocol behavior and command table.
3. The relevant `docs/*.md` page for the task.

Do not re-derive state from git history.

## 2. Confirm the working tree

```bash
git log --oneline -10
git status
```

If the tree is dirty, finish or stash before starting a new feature.

## 3. Confirm a clean baseline

```bash
make lint
make test
make build
```

Lint and tests must pass before changing anything.

## 4. Device check (hardware work only)

```bash
bin/disto scan 10                          # adapter + advertisement
bluetoothctl info <address>                # Paired/Bonded/Connected
hcitool con                                # must show AUTH ENCRYPT
bin/disto cmd <address> "getSoftwareVersion app"
```

On macOS (CoreBluetooth, no MAC addresses):

```bash
./bin/disto scan 8                # lists a per-Mac UUID
./bin/disto info --auto           # model/battery + pairing prompt
./bin/disto measure --auto        # raiseEvent 300 then 10
```

The DISTO advertises only when its Bluetooth icon is on and it is not connected
to the phone app. Low battery also drops the link.

## 5. Pick the next feature

Take the first unchecked item in **Next up**. For each feature:

1. Verify the behavior against the hardware or the official SDK; record it in
   `LEICA.md`.
2. Write the spec first where the behavior is pure.
3. Satisfy the **Definition of done** in `AGENTS.md`.
4. Commit atomically with the `disto: ...` message format.

## Environment notes

- btleplug is the default transport on all platforms: `make build` produces
  `bin/disto` with the Rust bridge (Linux/BlueZ, macOS/CoreBluetooth,
  Windows/WinRT). `make build-bluez` makes a BlueZ-only binary without Rust.
- Linux runtime: BlueZ + system D-Bus + `libdbus-1.so.3`; build-time
  `libdbus-1-dev` for the bridge.
- macOS: setup, per-terminal Bluetooth permission, the HID-bond quirk and
  troubleshooting live in [macos.md](macos.md). Windows is unverified.
- `bluez` tools (`bluetoothctl`, `hcitool`, `gatttool`) are useful for
  diagnostics but not required at runtime.
- `libdisto_ble` is linked with an `@rpath` into
  `native/disto_ble/target/release` on macOS and an rpath on Linux.
- To hand the DISTO to another host, run `bin/disto disconnect` (cached
  address by default). On BlueZ it clears the trusted flag, so `bluetoothd`
  stops reconnecting; `hcitool con` should then show no link.
- Firmware updates are **only** through the official Leica DISTO Plan mobile
  app; never flash from this repo.
