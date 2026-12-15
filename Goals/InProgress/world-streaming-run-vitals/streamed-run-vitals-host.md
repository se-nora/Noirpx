---
id: streamed-run-vitals-host
title: Show streamed-run health and death in the app
status: inprogress
priority: 16
complexity: 4
track: noita
depends: [streamed-run-vitals-core, streamed-showcase-capture, world-streaming-title-entry]
blocked-by: []
areas: [host, simulation-worker, app-host, hud, streaming]
group: world-streaming-run-vitals
runner: claude
---

## Why
The app publishes a neutral health value and a playing outcome for every
streamed tick (`SnapshotBundle.from(streamed:)`), so the health bar never
moves and a streamed run cannot reach the death screen. With health and death
in `StreamedRun`, the host has to publish them and behave as it does for a
Cave Run. Serves PLAN.md pillar 5 (Player survival kit).

## Scope
- `AppleHost/SnapshotBundle.swift` (`from(streamed:)`): publishes the run's
  health, maximum health, outcome and damage cause.
- `AppleHost/SimulationWorker.swift` (streamed path): stops ticking the run
  after a non-playing outcome, as the Cave Run path does; Restart and New Run
  start a fresh streamed run with full health.
- `AppleHost/GameModel.swift`: the existing transition to the death state and
  the death summary work for a streamed run, with depth from the streamed
  spawn row.
- `Sources/HUDRender/UICatalog.swift`: an entry for the streamed HUD at
  reduced health if the picture differs from the Cave Run entry.
- Docs: `docs/interfaces/world-streaming.md` ("Streamed run in the app").
- Non-goals: new HUD elements (`world-streaming-run-hud-map`), saving
  health (`world-streaming-modified-chunk-persistence`), the richer death
  summary (`run-death-summary-screen`).

## Acceptance
- A host test (`AppleHostTests/StreamedRunHostTests.swift`) drives a streamed
  run into a fall longer than 24 cells and into a hazard: the published
  health drops, the outcome becomes died at health 0, the worker publishes no
  further ticks, and Restart publishes full health at the start cell.
- A model test shows `GameModel` reaches the death state from a streamed
  bundle and shows the depth reached.
- Release screenshots of the HUD at reduced health and of the death screen in
  a streamed run, recorded with `goalq.py visual`.
- Showcase: one streamed scenario under `Sources/SandboxScenarios/Scenarios/`
  takes fall damage and a hazard hit; a test asserts both health losses happen
  inside its `durationTicks`; the MP4 rendered with
  `CaptureComparison --scenario <id> --out .goal/showcase/<id>.mp4` is in the
  QA evidence by absolute path.
