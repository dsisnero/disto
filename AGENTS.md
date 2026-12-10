# disto

> **How to resume:** read [docs/resuming.md](docs/resuming.md), starting at its
> **Where we are** block, then skim `git log --oneline -10` and `git status`.
> Run `make lint`, `make test`, and `make build` before changing anything.
> Details: [docs/resuming.md](docs/resuming.md). Do not re-derive state from git
> history.

Crystal client and CLI for **Leica DISTO** laser distance meters over Bluetooth
LE. BLE goes through a cross-platform btleplug bridge (Linux/BlueZ,
macOS/CoreBluetooth, Windows/WinRT) by default, with an in-process BlueZ
backend available on Linux. Includes a device-neutral
`Disto.open`/`Disto::Session` API, BLE app-mode triggering, auto-connect
supervision with fibers/channels, unit formatting, a command catalogue, and a
local web UI.

## Commands

```bash
make install   # fetch shard dependencies
make update    # update shard dependencies
make format    # crystal tool format src spec examples
make lint      # format check + ameba src spec
make test      # crystal spec
make build     # btleplug bridge -> bin/disto (default transport, needs Rust)
make release   # --release, dynamic bridge -> bin/disto-release
make build-static  # --release + static bridge -> bin/disto-static (portable)
make build-bluez  # BlueZ-only -> bin/disto-bluez (no Rust)
make native    # cargo build the btleplug C ABI -> native/disto_ble/target
make example   # run examples/measure.cr against hardware
make clean     # remove ./temp/* scratch artifacts
```

## Docs

- [Resuming work](docs/resuming.md)
- [macOS setup](docs/macos.md)
- [Architecture](docs/architecture.md)
- [Development](docs/development.md)
- [Coding Guidelines](docs/coding-guidelines.md)
- [Testing](docs/testing.md)
- [PR Workflow](docs/pr-workflow.md)
- [Leica device/protocol notes](LEICA.md)

## Principles

1. Real hardware and firmware behavior are the source of truth. Record verified
   findings (UUIDs, commands, responses, firmware versions) in `LEICA.md`.
2. Keep protocol decoding pure and testable without Bluetooth; captured packets
   belong in specs.
3. Keep the transport seam (`Disto::Transport`) platform-neutral. Linux/BlueZ is
   the only implemented backend; do not leak BlueZ types into the protocol or
   client layers.
4. Use fibers/channels for concurrency. Never block the Crystal scheduler with a
   long D-Bus read; poll cooperatively and yield.
5. Commit one completed feature at a time.
6. Never flash firmware from this repository. Firmware updates go through the
   official Leica DISTO Plan app.
7. Keep device-family differences in `Disto::Profile` and measurement
   normalization in `Disto::Reading`. Never branch on a model string or a
   packet layout in `Session`, `Client`, the CLI or the web UI; extend the
   profile table instead.

## Session continuity (read this first)

At the start of every session:

1. Read [docs/resuming.md](docs/resuming.md) and its **Where we are** block for
   the current focus and ordered next steps. Follow only the linked docs needed
   for the task; do not read the whole repo history.
2. Skim `git log --oneline -10` and `git status` to confirm the working tree.
3. Run `make lint`, `make test`, and `make build` before changing code.

See [docs/resuming.md](docs/resuming.md) for the full checklist.

### Definition of done for every feature (required)

A feature is complete only when all of the following are true:

1. the API/CLI surface is implemented;
2. specs exist and pass (pure protocol tests where possible, fake transport for
   client/auto logic);
3. gates pass: `make lint`, `make test`, and `make build`; for the native
   bridge also `make lint-native` and `make test-btleplug`;
4. user-facing docs (`README.md`, `LEICA.md`, and the relevant `docs/*.md`) are
   updated;
5. `docs/resuming.md` **Where we are** is refreshed (current focus + next up);
6. any intentional divergence, firmware dependency, or unsupported command is
   documented.

### Commit message

Start with `disto:` and a one-line feature name, then bullets for what changed,
then the gate results and any device/firmware notes. Include new/changed files
so a new session can resume from the commit alone.
