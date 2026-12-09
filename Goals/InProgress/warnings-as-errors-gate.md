---
id: warnings-as-errors-gate
title: Replace the clean-build warning gate with warnings-as-errors
status: inprogress
priority: 2
complexity: 6
track: infra
depends: [zero-build-warnings]
blocked-by: []
areas: [tooling, tests-infra]
runner: claude
---

## Why

The project owner wants faster checks: with the warnings gone, only new ones
matter. `scripts/warning-gate.py` runs three clean builds (package with tests,
macOS app, iOS app) in every `scripts/checks.sh` mode, about 7 minutes on this
machine under heavy load. It builds clean because an incremental build does not
repeat the warnings of files it does not recompile. With warnings as errors, a
file with a warning never compiles successfully, so no cache can hide it.

## Scope

- Replace the three clean builds with warnings-as-errors on normal incremental
  builds.
- Likely shape, each setting verified against the toolchain's documentation
  before use: in `Package.swift`, raise the tools version from 6.0 as far as
  needed (local toolchain: Swift 6.4.2) and treat all warnings as errors in
  every target; in `Noirpx.xcodeproj`, set `SWIFT_TREAT_WARNINGS_AS_ERRORS`.
- Keep iOS compile coverage: the iOS simulator build stays in the checks.
- Warnings-as-errors does not catch warnings from the linker, Metal, the Xcode
  project or tools (`Tests/WarningBaseline.txt` holds one, from AppIntents).
  Keep them covered, or record each loss in `## Result` for the owner to
  decide.
- Any warning now stops a day-to-day development build too. State that effect
  in `## Result`.
- `AGENTS.md` "Build warnings", the header of `scripts/checks.sh`, the gate
  scripts and their tests describe the new design only.

## Acceptance

- A deliberately added warning fails the checks in both a cold and a warm build
  directory, for each of the package, the macOS app and the iOS app.
- Check time before and after is measured on the same machine, with the load
  stated, and recorded in `## Result`.
- `AGENTS.md` "Build warnings", the gate scripts and their tests match the new
  design.
- `scripts/checks.sh <worktree> --full` passes.

## Result

Swift warnings are now compile errors everywhere: `Package.swift` (tools 6.2)
sets `.treatAllWarnings(as: .error)` on all 13 targets, and the Xcode project
sets `SWIFT_TREAT_WARNINGS_AS_ERRORS = YES` (both are needed: the project
setting alone does not reach package compiles inside xcodebuild).
`scripts/warning-gate.py` no longer builds; it scans build logs for the
remaining non-Swift warnings (linker, tools) against `Tests/WarningBaseline.txt`.
`scripts/checks.sh` gates each incremental build on its own log right after it
builds (package with tests, macOS Debug build-for-testing, iOS Simulator), and a
per-build marker in `.build/checks-logs/` rebuilds only the build that failed
the gate cold on the next run until it passes. `--update` is gone: lowering the
baseline is a hand edit. AGENTS.md, README, PLAN (Toolchain) and the checks.sh
header describe this design.

Evidence (logs in the goal worktree's `.goal/m4/`): a probe warning fails with
`error:` in package, macOS and iOS builds, warm and cold (run directly with the
checks' commands in a scratch copy; the failure path through `checks.sh` itself
was shown for the macOS app probe); app-source, AppleHostTests, test-target and
debug-config probes fail too; a new linker warning fails the gate, AppIntents
passes, a warm log without it passes; `xcodebuild clean` re-emits the linker
warning for macOS and iOS; marker cycles behave as specified.
`checks.sh --full` exit 0 cold and warm. Release app builds and opens on the
title screen (headless capture).

Timing (indicative only: load differed between runs, background priority):
old gate (three clean builds) 345 s at load 34.6. New gate cost inside `--full`:
warm 43 s (mac 28 + ios 11 + package 4 + gates) at load 102; cold, in a fresh
worktree, 442 s (mac 80 + ios 90 + package 272), part of which the old flow
also paid in its unit-test step. Whole `--full` cold 1180 s at load 22.9, warm
318 s at load 102.3.

Day-to-day effect: any Swift warning (`#warning`, the repo's own
`@available(*, deprecated)`, SDK deprecations after an Xcode update) now stops
every SwiftPM and Xcode build. A gate failure now stops checks before the unit
tests. After a gate failure the next checks run rebuilds
that build cold until the gate passes. Checks share `DerivedData/mac` and
`DerivedData/ios-simulator` with day-to-day builds: do not build in a worktree
while its checks run.

Coverage losses for the owner to decide:
1. A linker or tool warning prints only when its step runs; if a day-to-day
   build or earlier run already ran it, no checks run sees it (delivery
   included). Only a warning the gate has once seen is forced to repeat.
2. A fixed baselined warning can stay in the baseline unnoticed (the "fixed"
   check is gone).
3. `--ios` compiles the package only in debug.
4. Linker warnings never fail a build on their own. Follow-up:
   `-Xlinker -fatal_warnings`.
5. `--quick` without `NOIRPX_WARNING_GATE=1` builds no apps (unchanged).
6. No check compiles `iOSDeviceTests`; the Release macOS app log (`--full`
   hosted tests) is not scanned. Metal shaders compile at run time
   (`AppleHost/MetalRenderer.swift`), so no Metal build warnings exist.
7. Markers live in `.build`; deleting `.build` loses them while DerivedData
   stays warm. A marked build that fails to compile stays marked.

Follow-ups outside this repository: `~/.config/opencode/agents/noirpx-implementer.md`
tells agents to run bare `python3 scripts/warning-gate.py`, which now exits 2
(`--logs` is required; run `scripts/checks.sh <wt> --quick` instead);
`merge-goal.sh` still has a "three clean builds" comment. Follow-up goal
`checks-build-hang-guard` (Todo): no hang guard on the standalone
`swift test list` and xcodebuild steps; a gate failure from a grown baseline
marks a healthy build for a cold rebuild. Test ids go to
`.build/checks-logs/package-<cfg>.tests`, off the screen.

Unverified: iOS device builds; a Debug app launch (Release launched); the
cause of occasional slow warm macOS builds with no source change.
