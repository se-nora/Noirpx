---
id: docs-jump-buffer-consistency
title: Docs consistency after the jump buffer and a scratch file cleanup
status: planning
priority: 70
complexity: 1
track: infra
depends: [character-input-buffer]
blocked-by: []
areas: [docs-interfaces]
runner: claude
---

## Why

`character-input-buffer` raised `SaveCodec.rulesVersion` to 28 and left a few stale statements in interface docs, plus an empty scratch test file it could not delete in its unattended session.

## Scope

Docs and one file deletion only, no behavior change.

- `docs/interfaces/materials-reactions.md` lines 135 and 208 say "rulesVersion 26"; state the current value (28) or, better, reword so they no longer hard-code a number that goes stale.
- `docs/interfaces/host-and-input.md` lines 319-320 say macOS sets `jump` continuously, but the adapters are edge-triggered; correct the sentence to match `Sources/InputAdapters/`.
- Delete the empty scratch file `Tests/SandboxScenariosTests/TmpMeasure.swift` if it is still present (check `git ls-files` first; if it was never committed, nothing is left to do).

## Acceptance

- `grep -rn "rulesVersion 26" docs` finds no stale hit.
- `host-and-input.md` describes the adapters' edge-triggered jump accurately, checked against the adapter source.
- `Tests/SandboxScenariosTests/TmpMeasure.swift` does not exist on the branch.
- `scripts/checks.sh <worktree> --quick` still passes; no source file other than the deletion changes.
