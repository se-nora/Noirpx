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

## Result

A streamed run now shows its real health and death in the app. `SnapshotBundle.from(streamed:)` publishes the run's health, outcome and cause of death (level, flask, gold and kills stay neutral). `SimulationWorker.advanceStreamedRun` publishes the died bundle once and then holds it until Restart or New Run. The death screen shows the streamed depth (-1 - y) and the cause. Headless gained a `health` state field, `until hurt`, and the routes `streamed-hurt` and `streamed-died`; `streamed-corridor` and `streamed-map` were re-seeded so they survive. Docs, README and the game-states list are updated. A new showcase scenario `streamed-fall-then-hazard` (fall at tick 185, creature bite at tick 358, alive at 90 HP, 388 ticks) is in the catalog with a test and a fingerprint.

Evidence: code review APPROVE; host tests 46/46; package filter 313 passed; `checks.sh --quick` green with the warning gate at zero; Release headless screenshots of the hurt HUD (health 78) and the death screen (Depth 2217, Cause: fall, health 0) recorded with goalq visual; red-first run on HEAD with only the test setter added: 19 of 38 host tests fail. QA: pass with caveats. PO: accept.

Deviations and notes:
- The showcase's second hit is a creature bite, not lava, acid or fire. A probe of about 960 candidate seeds and windows found no generated-world fall followed by such a hazard pocket, and `StreamedSandboxRunner` rejects `.paint`. Environmental hazard damage is covered by the host test with real lava.
- No UICatalog entry: the health bar is shared with Cave Run and `streamed-hud` already covers the Depth line.
- The red check on a separate main checkout could not be run (editing the redcheck worktree was denied); the red-first run above on HEAD is the substitute.

Unverified: the showcase MP4 was rendered but not viewed (ffprobe denied); no physical-device evidence; nobody clicked Restart or New Run in the running app after a streamed death (worker and model tests cover it); `--full` checks run in merge-goal.sh.

Follow-ups:
- Support `.paint` in `StreamedSandboxRunner` and add a streamed showcase with an environmental hazard after a fall.
- The streamed death screen's biome label comes from the spawn band (`SnapshotBundle.swift` biomeName), which is wrong for deep deaths.
- `sessionBestDepth` and `sessionBestLevel` now take streamed depth and are shared with Cave Run (GameModel.swift:1775-1781); decide whether to separate them.
- `runDeathCaptured` is never reset on Restart (predates this goal).
- `streamed-run`, `streamed-gallery` and `explosion-brush` use random seeds, so a creature bite could kill within about 2 s; pin their seeds.
- PLAN.md lines 121 and 149 still list the streamed health HUD and death as planned.
- The `until hurt` doc says "a run is on screen" but the code needs appScreen == .playing.
