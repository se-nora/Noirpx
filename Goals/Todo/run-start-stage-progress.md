---
id: run-start-stage-progress
title: Show real generation stages on the run-start loading screen
status: todo
priority: 35
complexity: 3
epic: interface
depends: []
blocked-by: []
areas: [app-host, simulation-worker]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

PLAN.md pillar 6. The run-start loading screen stays at "Generating world…",
"0 / 4 (0%)" with an empty bar until the first frame. `CaveRun.init` reports its
stages, but `CaveRunSession.progressCallback` (`AppleHost/SimulationWorker.swift`)
is never assigned, so restart, new run and boss-arena start pass `nil`. The
worker's own callback only carries `.error`.

## Scope

- Delete the `CaveRunSession.progressCallback` field. `restart`, `newRun` and
  `bossArenaRun` take the worker's callback as a parameter. A field would be lost
  again where a loaded save replaces the session.
- Shown stages are exactly what the core reports: world generation (0 to 4 of 4)
  and creature placement (0 to 2 of 2), each with its own title, message and bar.
- Remove the `audioSetup` stage from `LoadingProgress`, `LoadingScreenInput`,
  `LoadingProgressReducer` and `GameModel.handleSimulationProgress`. No audio
  load signal feeds it, so showing it would be made-up progress.
- `beginRunLoading` starts with no `current` or `total`, so there is no bar until
  a real report. Streamed starts and save loads report no stages and keep the
  title and message only.
- The reducer also drops a lower `current` within the same stage.
- Short stages: no minimum display time and no animation or delay. A stage that
  passes between two drawn frames is simply not seen, and the screen closes on
  the first valid frame as today.
- `Sources/HUDRender/UICatalog.swift`: add entries for the no-bar start state and
  the creature placement stage.

Non-goals: progress for streamed starts and save loads, a combined overall bar,
level builds between levels (`level-build-indicator`).

No showcase scenario: scenarios cannot show the loading screen. Say so in
`## Result`.

## Acceptance

- [ ] A host test sets the worker's progress callback and records, in order,
      world generation 0...4 then creature placement 0...2 for restart, new run
      and boss-arena start. It fails on the current code.
- [ ] The same sequence is recorded for a restart after a save was loaded.
- [ ] Tests: the initial loading state has no bar; the reducer drops an older
      stage and a lower count.
- [ ] `grep -rn audioSetup AppleHost AppleHostTests Sources Tests` is empty.
- [ ] `scripts/noirpx-headless goto cave-run --out <new dir>` passes.
- [ ] `HUDRender --catalog` renders the new loading entries.

## Result

Not started.
