# Resuming Work

This is the first thing to read in a new session. It takes a few minutes to get
back to a known-good state.

## Where we are

- **Current focus:** Linux BlueZ transport (working) plus a cross-platform
  btleplug transport (`native/disto_ble`, working on Linux). Verified BLE app
  mode: discovery, bonding, `raiseEvent` triggering, fiber/channel auto-connect,
  unit/precision formatting, command catalogue and local web UI.
- **Next up:**
  1. Identify the effects of accepted `raiseEvent 0–3` and `14–29` (laser on/off,
     tracking, keys?) and add named commands. `raiseEvent 13` drops the link.
     The SDK names only 10/100/200/300; the newer event UUIDs `0130`/`0131`
     (`DS_KEY_EVENT`/`DS_GENERAL_EVENTS`) are not exposed by the X4-1.
     `d2relay` shows X3 needs `raiseEvent 100` to enable reporting, uses `10`
     to measure, and treats `12` as harmful; X4 accepts `11`/`12` and rejects
     the X3 keepalive `400`. Laser control is still unresolved.
  2. Broadcast measurements to multiple web/SSE clients instead of competing
     consumers.
  3. Test `Disto::Transport::Btleplug` on macOS (CoreBluetooth) and Windows
     (WinRT): `make native && make build-btleplug`, then `scan`/`info`.
  4. Add auto/web specs backed by a fake transport.
  5. Package the btleplug build: bundle `libdisto_ble` (or switch to the
     `staticlib` output) so `bin/disto-btleplug` does not depend on the cargo
     target directory.
- **Known good state:** `make lint`, `make test` (34 examples), `make build`,
  `make native`, `make build-btleplug` and `make test-btleplug` pass. Firmware
  `1.2.1.49` was observed during development; the user later updated to the
  latest release, so re-check with
  `bin/disto cmd <address> "getSoftwareVersion app"`.
- **Device notes:** the X4-1 needs a bond (`AUTH ENCRYPT`); commands are ASCII +
  CRLF on characteristic `0120`, replies on `0121`/`0122`, measurements on
  `010d`. See `LEICA.md`.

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

- Linux is the only tested platform: BlueZ + system D-Bus + `libdbus-1.so.3`.
  The btleplug bridge targets macOS/Windows as well but is unverified there.
- `bluez` tools (`bluetoothctl`, `hcitool`, `gatttool`) are useful for
  diagnostics but not required at runtime.
- The btleplug bridge needs `libdbus-1-dev` at build time on Linux and links
  `libdisto_ble` with an rpath into `native/disto_ble/target/release`.
- To hand the DISTO to another host, run `bin/disto disconnect` (cached
  address by default). On BlueZ it clears the trusted flag, so `bluetoothd`
  stops reconnecting; `hcitool con` should then show no link.
- Firmware updates are **only** through the official Leica DISTO Plan mobile
  app; never flash from this repo.
