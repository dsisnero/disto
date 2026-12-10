# Leica DISTO X4-1 notes

Everything here was verified against a DISTO X4-1. Firmware `1.2.1.49` was
observed during development; the device was later updated to the latest
release, so re-check the version before relying on a firmware-specific note.
The command catalogue comes from the official Leica DISTO Plan SDK
(`assets/disto-sdk-commands/commands.json`).

## App features (DISTO Plan)

The official app adds project/sketch management on top of the meter's own
functions: plans and as-built drawings, P2P measurements, Smart Room, area /
volume, pointfinder camera, height tracking, stake out, timer, memory and
firmware updates. The meter's own keys still work; app mode is only the
transport.

## BLE app mode

Service `3ab10100-f831-4395-b29d-570977d5bf94`:

| UUID suffix | Use | Flags |
|-------------|-----|-------|
| `010c` | model name | read |
| `010d` | basic measurement packet | read, indicate |
| `010f` | P2P | read, indicate |
| `0110` | IMU quaternion | read, indicate |
| `0111` | IMU acc/rot | read, notify |
| `0112` | magnetometer | read, indicate |
| `0120` | command channel (write) | write |
| `0121` | DistoCom transmit (replies) | read, notify |
| `0122` | DistoCom events | read, notify |

- **Bonding is required.** An unencrypted link connects but never answers.
  `hcitool con` must show `AUTH ENCRYPT`.
- Commands are ASCII + `\r\n` written to `0120`.
- Replies are ASCII lines on `0121`/`0122`, e.g.
  `getSoftwareVersion:1.2.1.49`.
- Measurements are indications on `010d`: three little-endian floats
  (metres, radians, direction) + unit codes + counter/flags.

## Commands

Run `bin/disto commands [measure|info|update|legacy]`.

| Category | Name | Payload | Notes |
|----------|------|---------|-------|
| measure | Trigger | `raiseEvent 10` | single shot, verified |
| measure | Trigger alt | `raiseEvent 11` / `12` | also fires, verified |
| measure | StartMeasurePlan | `raiseEvent 100` | measure-plan mode |
| measure | StartSmartRoom | `raiseEvent 200` | smart-room mode |
| measure | StartBaseMode | `raiseEvent 300` | send before triggers |
| info | GetSoftwareVersion | `getSoftwareVersion app` | returns firmware |
| info | GetSerial | `getSerial` | serial number |
| info | GetBrand / GetID | `getBrand` / `getID` | identity |
| update | UpdateActivate | `activate` | firmware update |
| update | UpdateWrite | `update write` | firmware data |
| update | UpdateChecksum | `update checksum` | firmware checksum |
| legacy | Distance / Laser / Tracking | `g` / `o` / `p` / `t` / `s` | rejected on X4-1 |

### Probed `raiseEvent` space

Measured with `bin/disto probe-events ADDRESS 0 40` on firmware 1.2.1.49:

| Event range | Result |
|-------------|--------|
| `0–3` | accepted (`raiseEvent: !`); effect not yet identified (laser/key?) |
| `4–9` | `@E_INVALID_PARAM` |
| `10` | distance trigger (verified) |
| `11–12` | also trigger a measurement (verified) |
| `13` | drops the BLE link; avoid |
| `14–29` | accepted; effect not yet identified |
| `30–40` | `@E_INVALID_PARAM` |
| `100` | measure-plan mode |
| `200` | smart-room mode |
| `300` | base/app mode; may reply `3` instead of `!` |

`raiseEvent` acknowledgements can arrive twice. Use `bin/disto event ADDRESS N`
to send one event, or `bin/disto probe-events` to sweep a range. Add `--watch`
to announce each event before sending it (with `--pause=MS`) for visual
observation.

### Transport parity (btleplug)

The cross-platform transport (`DISTO_TRANSPORT=btleplug`) was verified against
the same X4-1: scan, GATT discovery, `getSoftwareVersion app`,
`raiseEvent 100/300/10`, replies on `0121`/`0122` and measurements on `010d`
match the BlueZ transport byte for byte. `010c`, `2a29` and `2a19` reads return
the same model, manufacturer and battery values.

Observed firmware behavior, independent of transport: the X4 does not always
emit a fresh `010d` indication for `raiseEvent 10` when the reading is
unchanged. Move the device to a different target (or press the measure key) to
force a new packet; a re-trigger at the identical distance can be silent.

### Independent findings (d2relay, Disto_Control)

The X3 reverse-engineering in [sedlak477/d2relay](https://github.com/sedlak477/d2relay)
is the best public source for this command channel. It found the same
`0120`/`0121`/`0122` split and the desktop software's vocabulary:

```text
raiseEvent 10    raiseEvent 100    getDiscoStatus
raiseEvent 11    raiseEvent 300    getLevelStatus
raiseEvent 12    raiseEvent 400    getSoftwareVersion
                                   getSoftwareVersion app
```

Key facts:

- **`raiseEvent 100` is the enable.** On X3, subscribing to `010d`/`010f` is not
  enough; without this write the BLE side stays silent for the whole session.
  Our startup now sends `getSoftwareVersion app`, `raiseEvent 100`, then
  `raiseEvent 300`.
- `raiseEvent 10` measures immediately. The desktop software also routes
  "laser on" to the same command on X3.
- **`raiseEvent 12` is harmful on X3**: it answers error `245`, leaves the laser
  alone, and stops reporting until reconnect. On the tested **X4 it is accepted
  and triggers a measurement**, so firmware behavior differs; treat it as
  firmware-specific.
- `raiseEvent 400` is the X3 desktop keepalive; the **X4 rejects it** with
  `@E_INVALID_PARAM`.
- Laser control remains unresolved on X3; `raiseEvent 11` exists but was never
  safely traced. On X4, `11` and `12` both trigger measurements.

`3ab10122` (`COM_EVENT`) pushes unsolicited ASCII event numbers. The desktop
software's `eX3DistoEventOrStatus` enum is dense `0–12`:

| Code | Name |
|------|------|
| 0 | BtUnknownEventOrStatus |
| 1 | BtEventOk |
| 2 | BtEventBack |
| 3 | BtEventCancel |
| 4 | BtDiscoConnected |
| 5 | BtDiscoConnectedCalibrated |
| 6 | BtDiscoDisconnected |
| 7 | BtDiscoError |
| 8 | BtDiscoMoveAlert |
| 9 | BtRaiseEventAck |
| 10 | LevelStatusNotLeveled |
| 11 | LevelStatusLeveled |
| 12 | BtSoftwareVersion |

A wire value of `14` has been observed outside the enum; the translation is
unknown. `bin/disto commands event` lists these.

`drizdar/Disto_Control` is an older classic-BLE collector (`char-write-cmd ...
67` = `g`), useful only as confirmation of the legacy path.

### What the SDK does and does not name

The official DISTO Plan SDK (`disto-sdk-commands/commands.json`) defines only
four `raiseEvent` payloads: `10` (DistanceDC), `100` (StartMeasurePlan),
`200` (StartSmartRoom), `300` (StartBaseMode). There is **no enum or name** for
`0–3` or `14–29`; they are accepted by the firmware but not used by the app.

The newer SDK JSON also declares `DS_KEY_EVENT` (`3ab10130`),
`DS_GENERAL_EVENTS` (`3ab10131`), `DS_LED_CONTROL` (`3ab10132`),
`DS_SET_PASSWORD` (`3ab10133`) and `DS_DEVICE_NAME` (`3ab10134`). A GATT probe
of the updated X4-1 shows only `010c–0122`; those `0130–0134` characteristics
are not exposed by this model/firmware.

Public sources (Leica connectivity docs, app SDK, forums, code search) do not
publish a numeric event map. Listing the SDK UUIDs:

```sh
bin/disto commands uuid
``` Events `0–3`
and `14–29` are accepted by the firmware but are not named by the official SDK;
they are the next candidates for laser/tracking/key mapping.

## Firmware updates

Only through the **Leica DISTO Plan** mobile app over Bluetooth:

1. DISTO battery > 60 % (use fresh alkalines).
2. Disconnect any other central (Linux/phone).
3. App → My Devices → add/connect the DISTO.
4. Accept the update prompt, or Info → Check for updates.
5. Up to 30 minutes; the DISTO restarts afterwards.

After updating, re-pair from Linux and check:

```sh
bin/disto cmd ADDRESS "getSoftwareVersion app"
bin/disto trigger ADDRESS
```

## Accuracy vs display precision

The hardware accuracy is fixed (±1 mm typical). `--precision` and `--units`
only change how the app prints the received metres; they do not change the
measurement itself.
