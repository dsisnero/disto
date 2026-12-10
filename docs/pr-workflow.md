# PR Workflow

## Branch

Use a short feature branch from the main line:

```bash
git checkout -b disto-<feature>
```

## Implement

1. Read [docs/resuming.md](resuming.md) and the relevant docs for the task.
2. For device behavior, verify against hardware or the official SDK and update
   `LEICA.md`.
3. Add or update specs first where the behavior is pure.
4. Keep changes inside the appropriate layer (protocol, transport, client, auto,
   presentation).

## Before opening a PR

```bash
make format
make lint
make test
make build
# when touching native/disto_ble or the btleplug transport:
make lint-native
make test-btleplug
make build-btleplug
```

Update:

- `docs/resuming.md` **Where we are** (current focus + next up)
- `README.md` for user-facing CLI/API changes
- `LEICA.md` for verified device/protocol changes
- the relevant `docs/*.md` page

## Commit

Use one atomic commit per completed feature:

```text
disto: <feature>

- <what changed>
- <tests/docs>

Gates: make lint, make test, make build
Device: <firmware / device notes, if any>
```

## PR checklist

- [ ] API/CLI implemented
- [ ] Specs added/updated and passing
- [ ] `make lint`, `make test`, `make build` pass
- [ ] `make lint-native`, `make test-btleplug` pass (native bridge changes)
- [ ] Docs updated (`README`, `LEICA`, `docs/resuming`)
- [ ] No firmware flashing added
- [ ] Platform-specific code stays behind `Disto::Transport`
