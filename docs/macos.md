# macOS (CoreBluetooth)

macOS has no BlueZ. BLE goes through CoreBluetooth, which is only reachable from
Objective-C/Swift, so the Crystal client talks to
[`native/disto_ble`](../native/disto_ble) (a Rust `btleplug` bridge with a
blocking C ABI). Everything above the transport — protocol decoding, formatting,
`Auto`, the web UI — is the same code as on Linux.

Verified on macOS 27.0.1 (Apple Silicon, arm64) with a **DISTO X4-1**:
`scan`, `info`, `probe` and `measure`/`trigger` work.

## 1. Install the toolchain

Nothing here needs Homebrew for Bluetooth; only Crystal and Rust do.

| Tool | Why | Install |
|------|-----|---------|
| Xcode Command Line Tools | `clang`, the linker, and the macOS SDK that `cargo` and `crystal` both invoke | `xcode-select --install` |
| Crystal `>= 1.22.3` | the client and CLI | `brew install crystal` |
| Rust `>= 1.75` (cargo) | builds the `disto_ble` C ABI | `curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs \| sh` |

No `libdbus-1-dev` and no `bluez` packages: those are Linux-only.

```sh
xcode-select -p      # must print a path, e.g. /Library/Developer/CommandLineTools
crystal --version    # Crystal 1.22.3 [...]
cargo --version      # cargo 1.9x
```

If `crystal` cannot link (`ld: library not found for -lgc`), the Command Line
Tools are missing or broken: reinstall them and `brew reinstall crystal`.

## 2. Build

```sh
git clone <repo> disto && cd disto
shards install
make build           # native bridge + bin/disto (btleplug/CoreBluetooth)
```

`make build` runs `make native` for you. `make macos` is an alias kept for
convenience.

Do **not** use plain `shards build` / `crystal build` on macOS: without
`-Dbtleplug` the binary contains only the BlueZ transport and refuses to run.
`make build-bluez` exists for Linux hosts without Rust.

The executable links `libdisto_ble.dylib` through an `@rpath` pointing at
`native/disto_ble/target/release`, so `make native` must be re-run after a
`cargo clean`, and moving/copying the repository elsewhere means rebuilding
`bin/disto` too.

For a portable binary, build the static-bridge variant:

```sh
make build-static     # -> bin/disto-static (no libdisto_ble dependency)
cp bin/disto-static ~/bin/disto
```

It still links libc, libgc and OpenSSL dynamically; `crystal build --static`
is not possible on macOS (no static libc).

## 3. Allow Bluetooth access (once)

macOS gates CoreBluetooth behind a per-application privacy prompt. The prompt
is attributed to the **host app** — Terminal.app, iTerm2, VS Code, Ghostty, the
agent harness, *not* `disto`. The first `scan` triggers:

> "Terminal" would like to use Bluetooth.

Click **Allow**. If you clicked Deny (or never saw the prompt), enable the
terminal under **System Settings → Privacy & Security → Bluetooth**, then
restart that terminal.

Symptoms of missing permission:

- `connect …: no Bluetooth adapter found: turn Bluetooth on and allow this
  terminal in System Settings > Privacy & Security > Bluetooth`
- or `scan` returning an empty list while other apps see the DISTO.

## 4. Wake the DISTO

The DISTO only advertises when it is awake and idle:

1. Press a key so the display and the **Bluetooth icon** are visible.
2. Make sure it is **not connected to the Leica DISTO Plan phone app**
   (`Forget`/disconnect there first) — a connected DISTO stops advertising.
3. Use fresh AA cells. Low battery drops the link: a unit reporting **3 %**
   disconnected within seconds during testing. `disto info` prints a warning
   below 10 %.

## 5. Bond it (once)

CoreBluetooth exposes no pairing API, so the operating system owns the bond.
The X4-1 requires an **encrypted** link before it accepts commands on `0120`.

1. Run `./bin/disto info --auto`.
2. macOS shows a **Bluetooth Pairing Request**; click **Pair**.
3. If pairing fails, open **System Settings → Bluetooth**, find the DISTO under
   *My Devices* → **⋯ → Forget This Device**, then retry.

`bonded?`/`pair` in `Disto::Transport::Btleplug` are no-ops that always return
true, precisely because the OS handles this.

## 6. Connect and measure

```sh
./bin/disto scan 8        # discover (8 s)
./bin/disto info --auto   # model, manufacturer, battery, protocol
./bin/disto measure --auto
make example                       # the same through Disto::Session
```

`info` also prints the resolved dialect and capabilities, e.g.:

```text
model:        X4-1
manufacturer: Leica Geosystems AG
protocol:     X4-1 (modern protocol)
capabilities: tilt, direction
battery:      87%
notify:       12 subscribed, 4 failed
measurement:  0.694 m · tilt -0.51°
```

`measure` (alias `trigger`) puts the device in app/base mode
(`raiseEvent 300`), sends `raiseEvent 10`, and prints the first 20-byte
`010d` measurement it receives:

```text
0.694 m · tilt -0.51°
```

Other useful forms:

```sh
./bin/disto measure --auto --units ft-in --precision 2
./bin/disto watch --auto     # stream button presses / every indication
./bin/disto auto 2000        # reconnect forever, trigger every 2 s
./bin/disto serve 8080       # local web UI with a trigger button
```

### Running the example

The transport is chosen at compile time, so plain `crystal run` has no BLE
backend on macOS. Use the Makefile target:

```sh
make example
```

which expands to:

```sh
crystal run examples/measure.cr -Dbtleplug \
  --link-flags "-L$PWD/native/disto_ble/target/release -ldisto_ble \
                -Wl,-rpath,$PWD/native/disto_ble/target/release"
```

Running it without the flag now prints those instructions instead of a stack
trace.

### The DISTO is also bonded as a Bluetooth keyboard

The unit advertises a HID service next to the Leica service. Once macOS has
bonded it (the pairing prompt, or any keyboard-mode use), **macOS holds the HID
link open**, and a connected peripheral does not advertise — so a plain scan
shows nothing while the device is sitting right there:

```text
$ system_profiler SPBluetoothDataType | grep -A4 "DISTO X4"
Connected:
    DISTO X4 0740471:
        Address: F8:85:5C:59:F6:31
        Minor Type: Keyboard
        Services: 0x400020 < HID BLE >
```

`native/disto_ble` handles this: it asks CoreBluetooth for
`retrieveConnectedPeripheralsWithServices` on the Leica and HID services, so
`scan`, `info` and `measure` find the DISTO even while the OS holds the link.
Such a device prints `-` instead of an RSSI because it is not advertising.

You can also drop the link manually (diagnostics only):

```sh
brew install blueutil
blueutil --disconnect f8:85:5c:59:f6:31
```

`bin/disto disconnect` only drops our GATT link (macOS has no "untrust"
operation in the bridge), and the OS re-opens its HID link within ~25 s while
the bond exists. Closing it with `IOBluetoothDevice.closeConnection` behaves
the same way.

To make the Mac stop connecting **permanently**, *forget* the device:

> System Settings → Bluetooth → the DISTO's ⓘ button → **Forget This Device**

`blueutil --unpair` is a no-op on macOS 27: the private
`IOBluetoothRemoveDevice` symbol it calls no longer exists in the IOBluetooth
framework, so the command exits 0 without removing anything (verified here).
`--unpair` with `sudo` does not help either.

Note that app-mode pairing itself creates such a bond, so after forgetting, the
first `Disto.open` that needs an encrypted link shows the pairing prompt again
and macOS may resume holding a HID link. `native/disto_ble` attaches to that
link via `retrieveConnectedPeripheralsWithServices`, so this costs nothing
functionally — the device simply does not appear in a plain scan.

### Device identifiers are UUIDs, not MAC addresses
CoreBluetooth hides the hardware address. Scans therefore print a
per-Mac UUID instead of `AA:BB:CC:DD:EE:FF`:

```text
ADDRESS                              RSSI  NAME
83bfe968-6118-b251-e489-8e06aca8f373  -46  DISTO X4 0740471  [...]
```

The UUID is stable for a given Mac + DISTO, so you can capture it once and pass
it explicitly (`./bin/disto measure 83bfe968-…`). It will **not** match
on another Mac, and `Disto::Auto` caches whatever it last used in
`~/.config/disto/address`.

## Troubleshooting

| Symptom | Cause | Fix |
|---------|-------|-----|
| `no Bluetooth adapter found` | permission denied or Bluetooth off | enable the terminal in Privacy & Security → Bluetooth; turn Bluetooth on |
| empty scan, DISTO on | connected to the phone app, or asleep | close Leica DISTO Plan; press a key on the DISTO |
| link drops after a few seconds | low battery | fresh AA cells |
| `insufficient authentication` / write fails | not bonded / wrote too early | let the pairing prompt finish, or Forget the device and retry |
| `dlopen(libdisto_ble.dylib …) image not found` | repo moved after build | `make native && make build` |
| `ld: library not found for -lgc` | broken Command Line Tools | `xcode-select --install`, `brew reinstall crystal` |

## What is still macOS-specific work

- `Disto::Auto` rewrites `~/.config/disto/address` on every connect; the file
  holds a CoreBluetooth UUID on macOS, which is harmless but machine-local.
- Nothing in the client treats the identifier as a MAC, but CLI help still uses
  `AA:BB:CC:DD:EE:FF` as its example.
- Windows/WinRT is still untested.
