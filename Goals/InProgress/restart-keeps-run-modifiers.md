---
id: restart-keeps-run-modifiers
title: Restart keeps the chosen run modifiers
status: inprogress
priority: 35
complexity: 3
track: infra
depends: []
blocked-by: []
areas: [app-host, simulation-worker]
---

## Why

The title screen offers run modifiers (Hardcore, No Sanctuary, Pacifist), but
Restart rebuilds the run without them: a Pacifist run restarted with R is a
normal run with creatures again, a Hardcore run restarts at full health with
sanctuaries. Nothing documents this as intended; the modifiers are meant to be
a property of the run, and the HUD shows them on the run they were chosen for.
Confirmed by reading the code (not observed in the running app):

- `CaveRunSession.restart()` (`AppleHost/SimulationWorker.swift`, private
  struct near the end of the file) builds `CaveRun` with no `modifiers:`, so
  `.none`. `newRun(seed:modifiers:)` passes them on but does not store them.
- `.restart(newSeed: true)` calls `caveRunSession.newRun()`, also `.none`.
- The load path (`drainAndProcessCommands`, `.loadRun`) recreates
  `CaveRunSession(seed:phasedWorkerCount:)`, so a restart after loading a saved
  Pacifist run (the only modifier a save can hold) drops it too.
- `CaveRunSession.advanceLevel()` is never called and also builds without
  modifiers; levels and sanctuary exits inside a run keep them already
  (`CaveRun.nextLevel`/`exitSanctuary` pass `modifiers`).

Serves the run-customization work already merged (`seed-entry-run-customization`);
the run keeps the rules the player picked.

## Scope

Host-only change in `AppleHost/SimulationWorker.swift`; no change to
`GameModel`, the save format, the replay format or `SimulationCore`.

- Store the run's modifiers in `CaveRunSession` next to `seed` (default
  `.none`). `newRun(seed:modifiers:)` stores them; `restart()` builds the run
  with them; the `.restart(newSeed: true)` path keeps them (new seed, same
  modifiers); the load path seeds the new session with the loaded run's
  `modifiers`; `installStreamedRun` sets them back to `.none` (streamed runs
  have no modifiers), so the session always describes the installed run.
- Delete the unused `CaveRunSession.advanceLevel()` and the `level` field it
  and `newRun` maintain (never read), after a grep confirming no use.
- Decision recorded: Restart keeps the modifiers (same seed + same rules =
  the same run). A one-line revert if the owner wants a clean slate.
- Unchanged on purpose: the explicit New Run key, pause-menu New Run and the
  daily run keep sending `.none`; sandbox and streamed restart paths.
- Add `AppleHostTests/RestartKeepsRunModifiersTests.swift`, modelled on
  `HostPhasedScheduleTests` (`enqueueRunStart`, `pump`, `caveRunForTesting`;
  load via `SaveCodec().encodeRun(...)` and `.loadRun`) and
  `ReplayRecorderHostTests` (`header(of:).modifiers`).
- Showcase scenario: exempt (host run control; sandbox scenarios never use
  `CaveRunSession`). Say so in `## Result`.

## Acceptance

Each is a host test in the new file; the first is the regression test and must
fail on `main` (the tester reports `RED ON MAIN: <command> -> <failure line>`).

- After `.newRun(seed: S, modifiers: [.hardcore, .noSanctuary])` and
  `.restart(newSeed: false)`, `caveRunForTesting` has seed `S` and
  `modifiers == [.hardcore, .noSanctuary]`; for Hardcore the new run's health
  starts at 1.
- After `.newRun(seed: S, modifiers: .pacifist)` and `.restart(newSeed: true)`,
  the run has a seed different from `S` and `modifiers == .pacifist`.
- Loading a saved Pacifist run and then `.restart(newSeed: false)` gives a run
  with `modifiers == .pacifist`.
- A later `.newRun(seed:, modifiers: .none)` clears them: a restart after it
  has `modifiers == .none`; the same after a streamed run was installed.
- After a restart, the replay header's `modifiers` equals the new run's
  `modifiers.rawValue`.
- `HostPhasedScheduleTests` and `ReplayRecorderHostTests` pass unmodified, and
  `scripts/checks.sh <worktree> --quick` passes.

## Result

Implemented in commit 693d41ba7. All changes are in `AppleHost/SimulationWorker.swift`:

- `CaveRunSession` now stores `modifiers: RunModifiers` alongside `seed`
- `newRun(seed:modifiers:)` stores the modifiers; `restart()` builds the run with them
- `.restart(newSeed: true)` keeps modifiers (new seed, same modifiers) via `newRun(modifiers: caveRunSession.modifiers)`
- Load path (`applyLoad`) seeds new session with loaded run's modifiers
- `installStreamedRun` sets `caveRunSession.modifiers = .none` (streamed runs have no modifiers)
- Deleted unused `CaveRunSession.advanceLevel()` and `level` field (confirmed no use via grep)
- Added `caveRunSessionModifiersForTesting` accessor for test visibility
- Added `AppleHostTests/RestartKeepsRunModifiersTests.swift` with 7 acceptance tests covering all flows
- Exempt from showcase scenario (host run control; sandbox scenarios never use `CaveRunSession`)

Decision recorded: Restart keeps the modifiers (same seed + same rules = the same run). A one-line revert if the owner wants a clean slate.
