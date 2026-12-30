---
id: level-build-indicator
title: Show that the next level is being built
status: todo
priority: 25
complexity: 4
epic: interface
depends: [creature-boss-encounters]
blocked-by: []
areas: [app-host, simulation-worker, hud]
runner: claude
refinement-costs: 5.40
refinement-costs-architect: 2.14
refinement-costs-manager: 3.26
---

## Why

PLAN.md pillar 4 (descent and run structure). Leaving a sanctuary, or going to
the next level under the no-sanctuary modifier, builds the level on the
simulation worker inside its command drain. Nothing ticks or publishes until it
returns, so the last frame stays on screen with no sign the game is still
working. Level 8, which places the boss arena, has taken up to about 4.7 s on
the development Mac (noted as not verified in the `creature-boss-encounters`
result); iPhone is unmeasured.

## Scope

A HUD notice, "Building level N..." (N is the level being built), drawn over
the frozen frame.

- **Paths:** `.exitSanctuary`, and `.nextLevel` only under `.noSanctuary`, in
  `AppleHost/SimulationWorker.swift` (`drainAndProcessCommands`). Entering a
  sanctuary is cheap and shows nothing.
- **State:** the worker owns a lock-protected begin/end value (run generation
  and level). It is set after the command's state guards pass and before the
  build, and cleared after the new bundle is published or the build fails. An
  ignored command never sets it. No progress callback: `Sources/SimulationCore`
  stays unchanged.
- **Display:** `AppleHost/GameModel.swift` derives the notice in
  `displayState` without a latch of its own: only when the generation matches
  the current bundle's, no run start is pending, and the screen is `.playing`.
  A real host error message wins over the notice.
- **Look:** reuse the panel and placement of `HostErrorBannerComponent`
  (`InGameComponents.swift`) in a neutral colour; one `DisplayListState` field;
  one entry in `Sources/HUDRender/UICatalog.swift`.
- **Test seam:** a worker hook called after the state is set and before the
  build or the forced failure. `pump(steps: 0)` on an unstarted worker then
  observes the notice on the test thread; `LevelBuildFailureTests` already
  reaches both paths.
- **Headless:** no route reaches a level-7 sanctuary today. Add a headless-only
  command in the style of `boss-arena SEED` that installs a level-7 run already
  in its sanctuary, an `until level-building` condition that fails at once if
  level 8 is already up, a `levelBuild` field in `state`, a
  `scripts/headless-states/level-building.script` route and its line in
  `docs/game-states.md`. The route leaves the sanctuary the way the game does
  at delivery time (`click-tag exitSanctuary` today;
  `sanctuary-gameplay-space` replaces that button with a walk-in exit). The
  capture takes several frames, so the route reads `state` after it and fails
  unless the level is still building. Measure the build first; if the margin is
  thin, hold the build at the test seam until the capture is done, and make
  `stop()` release the hold.
- **Unchanged:** input handling (including a queued second Continue click),
  pause (the notice is hidden while paused and the build continues), music,
  replay, digests and saves.

Non-goals: the run-start loading screen and its stages (see
`run-start-stage-progress`), a progress bar or percentage, a full-screen
loading screen between levels (it would flash black and change the music), and
making generation faster.

No showcase scenario: sandbox scenes do not change levels. Say so in
`## Result`.

## Acceptance

- A host test reads `model.displayState` during and after a build: the notice
  names the new level during a sanctuary exit and a no-sanctuary next level,
  and is gone afterwards.
- The same test file covers: a failed build (notice cleared, existing failure
  message shown), a command that is ignored (never shown), a new run queued
  mid-build and a paused game (hidden), and sanctuary entry (never shown).
- `scripts/noirpx-headless goto level-building --out <new dir>` passes, its PNG
  shows the notice naming level 8 over the level-7 sanctuary, and `state` read
  after the capture still reports the build.
- The UI catalog (`HUDRender --catalog <dir>`) includes the notice.
- The diff changes nothing under `Sources/SimulationCore`, and existing tests
  pass.
- `## Result` records the measured build time from sanctuary exit into level 8
  on this Mac, under the load it was measured at; physical-iPhone timing stays
  unclaimed until the owner asks for a device run.

## Result

Not started.
