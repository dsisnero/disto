# Coding Guidelines

## Style and gates

- Run `make format` (Crystal formatter) before committing.
- `make lint` runs `crystal tool format --check src spec` and `ameba src spec`.
- Keep specs out of Ameba's scope (configured in `.ameba.yml`); specs still use
  the Crystal formatter.
- Prefer small, named methods over deep nesting. The protocol decoder and CLI
  dispatcher are exempted from cyclomatic-complexity checks.

## Layer boundaries

- `Protocol` must stay pure: no D-Bus, no files, no clock, no Bluetooth.
- `Transport` implementations own platform APIs. Never expose BlueZ/libdbus
  types above `transport/bluez.cr`.
- `Client` composes `Protocol` + `Transport`; it should not know about CLI
  formatting.
- Presentation code (CLI/web) uses `Formatter` for units and precision.

## Errors

- Raise `Disto::DBus::Error` for D-Bus failures; let the CLI's top-level rescue
  print a concise message.
- Best-effort setup (trust, pairing, startup commands) rescues and continues
  where the app can still function.
- Never swallow an error that means the device is unusable; surface it so
  `Auto` can reconnect.

## Concurrency

- Use fibers and channels for long-running work; do not spawn unbounded fibers
  per notification.
- Never block the scheduler with a long D-Bus read. Poll with a zero timeout and
  `sleep` between polls, as `BlueZ#receive` does.
- Prefer non-blocking channel sends for event streams (`select ... else`) so a
  slow consumer cannot stall the supervisor.
- Serialize writes through one command fiber; do not call `write` from multiple
  fibers concurrently.

## Device facts

- Record verified UUIDs, commands, replies and firmware versions in `LEICA.md`.
- Distinguish verified behavior from SDK-derived expectations in docs and specs.
- Never flash firmware from this repo; direct users to the official DISTO Plan
  app.

## Commits

Use `disto: <feature>` plus bullets and the gate results. One completed feature
per commit; update `docs/resuming.md` in the same commit.
