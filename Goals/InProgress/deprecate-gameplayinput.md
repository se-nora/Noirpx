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

`@available(*, deprecated)` was not added (warnings are errors, and the types are still the live input path), and nothing was deleted. Instead a ratchet check now fails on any new use:

- `scripts/legacy-input-check.sh` counts lines naming `GameplayInput`, `GameplayInputResult`, `GameplayControls`, `GameplayControl`, `HeldInput`, `ShimInputAdapter` per `*.swift` file under `Sources/`, `AppleHost/`, `Tests/`, `AppleHostTests/` and compares with `Tests/LegacyInputBaseline.txt` (35 files; `--print` regenerates it). Comments count. A new file or higher count exits 1; a lower count or vanished file passes with a "baseline can be lowered" note; a missing or malformed baseline exits 2.
- `scripts/test-legacy-input-check.sh` self-test (13 cases: the five required plus comment, duplicate, zero count, missing baseline, `--print` round trip, relative baseline).
- `scripts/checks.sh`: `legacy-input self-test` and `legacy-input` in `--quick`, `--full` and `--ios` (lines 254, 259, 287, 328, 334, 341).
- README paragraph; doc comment on `ShimInputAdapter` (the only Swift change, comment lines only; nothing under `Sources/GamePresentation/`, so no visual check: `goalq visual-required` answers not required).
- Original acceptance items not met here (deprecation attributes, `GameModel` off the shim, `InputMetalView*` without `GameplayControls`, removing the types) are carried by `Goals/Planning/remove-legacy-gameplay-input.md`, which depends on `keyboard-mouse-host-wiring`, `touch-adapter-host-wiring` and `remove-inputpayload-shim`.

Evidence (tester): self-test all cases passed; real tree PASS and `--print` identical to the baseline; independent `grep -w` count gives 35 files; `check-test-inventory.py` and its self-test exit 0; `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` PASS (warning gate PASS, 3652 xctest and 65 swift-testing passed).

Negative control (throwaway, reverted, `git status` clean):

    echo '// HeldInput' >> Sources/InputAdapters/BindingStore.swift && sh scripts/legacy-input-check.sh
    FAIL: Sources/InputAdapters/BindingStore.swift has 1 legacy input line(s) and no entry in .../Tests/LegacyInputBaseline.txt
    === legacy-input: FAIL ===   (exit 1)

Raised count: appending the same line to `AppleHost/GameModel.swift` gave `FAIL: AppleHost/GameModel.swift has 9 legacy input line(s), baseline allows 8`, exit 1.

QA skipped: no ui/rendering/host/input area, the diff touches no AppleHost/, Noirpx.xcodeproj/, Sources/GamePresentation/ or .metal path, and the reviewer's APPROVE plus the tester's PASS give command evidence for every criterion. Showcase scenario: exempt (tooling and a doc comment).

Unverified: `scripts/checks.sh --full` (merge-goal.sh runs it), app launch, an iOS build beyond `--quick`. `scripts/legacy-input-check.sh` is mode 644 (like 26 other scripts; `checks.sh` runs it with `sh`). Reviewer nits left: `--print` ignores BASELINE (self-test case wording), `unset CDPATH` not set, `iOSDeviceTests/` not scanned (0 uses).
