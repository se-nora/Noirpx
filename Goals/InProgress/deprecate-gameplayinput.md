---
id: deprecate-gameplayinput
title: Ratchet check against new GameplayInput/HeldInput/GameplayControls/ShimInputAdapter use
status: inprogress
priority: 25
complexity: 3
track: cleanup
depends: [gamemodel-adapter]
blocked-by: []
areas: [game-presentation]
group: input-controls-core
---

## Why

`GameplayInput`, `HeldInput`, `GameplayControls` and `ShimInputAdapter` are replaced by `InputAdapters`, but they are still the live input path on macOS and iOS (`GameModel` defaults to the shim; `InputMetalView*` build `GameplayControls`). `@available(*, deprecated)` cannot ship: every Swift warning is an error (AGENTS.md "Build warnings"), so any remaining use would break every build. They cannot be deleted yet either: that waits for `keyboard-mouse-host-wiring`, `touch-adapter-host-wiring` and `remove-inputpayload-shim`. This slice turns "no new use, enforced by review" into a failing check. Deletion is carried by `remove-legacy-gameplay-input`.

## Scope

- New `scripts/legacy-input-check.sh` (POSIX sh, style of `scripts/simcore-layout.sh`): counts lines per file matching the whole words `GameplayInput`, `GameplayInputResult`, `GameplayControls`, `GameplayControl`, `HeldInput`, `ShimInputAdapter` in `*.swift` under `Sources/`, `AppleHost/`, `Tests/`, `AppleHostTests/`; compares with the committed baseline `Tests/LegacyInputBaseline.txt` (`path<TAB>count`). Fails on a file without an entry or with a count above its entry; a lower count or a vanished file passes with a "baseline can be lowered" note. `heldInput` and `releaseHeldInput` do not match.
- New `scripts/test-legacy-input-check.sh` self-test against a scratch tree: new unlisted file fails, raised count fails, lowered count passes, vanished file passes, lowercase identifiers do not match.
- `scripts/checks.sh`: run both next to `simcore-layout` / `edit-convention` in every mode that runs them.
- A doc comment on `ShimInputAdapter` (`Sources/InputAdapters/ShimInputAdapter.swift`) marks it and the types it wraps (`GameplayInput`, `GameplayInputResult`, `GameplayControls`, `GameplayControl`, `HeldInput`) as legacy, with no attribute; `Sources/GamePresentation/` stays untouched so the goal needs no visual check. One docs line names the new check.
- Out of scope: any `@available` attribute, deleting any type, changing `GameModel`, the worker, `InputSlot`, `InputMetalView*`, `MetalSurface`, `PaintedBlastTrail` or tests; the warning baseline.

## Acceptance

- `sh scripts/legacy-input-check.sh` exits 0 and the baseline lists exactly today's matches; a grep reproduces each count.
- `sh scripts/test-legacy-input-check.sh` exits 0 and covers the five cases above.
- Adding a `HeldInput` use to an unlisted file makes the script exit non-zero naming the file (throwaway run, reverted; command and output in `## Result`).
- `grep -n legacy-input scripts/checks.sh` shows both steps in every mode that runs `simcore-layout`.
- The only Swift change is that doc comment; zero new warnings; `Tests/WarningBaseline.txt` and `Tests/ScenarioFingerprints` unchanged; existing tests green; `goalq.py visual-required deprecate-gameplayinput --worktree <wt>` answers not required.
- `## Result` names `remove-legacy-gameplay-input` as the carrier of the original acceptance items not met here.

## Result

Pending.
