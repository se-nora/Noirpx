---
id: world-streaming-run-hud-map
title: Depth readout and explored-world map for the streamed run
status: inprogress
priority: 5
complexity: 6
track: noita
depends: [world-streaming-host-integration, world-map-discovery, streamed-showcase-capture]
blocked-by: []
areas: [hud, ui, app-host, streaming]
runner: claude
---

## Why
In a streamed run the play HUD gives no sense of place: depth is computed for
the display state (`GameModel`, depth = spawn row minus character row) but only
the debug panel and the death summary print it, and no world map is created,
because a full-resolution map of 16,384 × 32,768 cells at Cave Run's 4 × 4
block size would take about 36 MiB. A player cannot tell how deep they are or
where they started in a world this large. PLAN.md lists navigation aids for
the streamed run as a gap. Serves PLAN.md pillar 4 (descent and run structure).

## Scope
- `Sources/GamePresentation` (HUD components and layout): a depth readout in
  the play HUD of a streamed run, depth = -1 - the character's y. Cave Run's
  HUD is unchanged.
- An explored-world map for the streamed world with a spawn marker, the
  character marker and the explored area, in a bounded memory budget: either a
  coarser block size than `WorldMap`'s 4 × 4 or tiles allocated only where the
  character has been. The pass picks one, states the cap in bytes and tests it.
  The map reads published bundles only and never mutates the world.
- `AppleHost/GameModel.swift`: creates and updates that map for a streamed run
  (it creates none today) and opens it with the existing map control.
- `Sources/HUDRender/UICatalog.swift`: entries for the streamed HUD with the
  depth readout and for the open streamed map.
- Docs: `docs/interfaces/hud.md` and the "Streamed run in the app" section of
  `docs/interfaces/world-streaming.md`.
- Non-goals: health and vitals (`world-streaming-run-vitals`), fast travel,
  biome names on the map, saving the explored state.

## Acceptance
- Presentation test: over a scripted descent the readout equals -1 - the
  character's y every tick, and the Cave Run display list is byte-identical to
  the one before the change.
- Map tests: the spawn marker is at the start cell; after a scripted walk the
  explored cells cover the walked path; the top row, the bottom row and both
  side edges of the world give no crash and a correctly placed marker
  (negative y included).
- A test fills the map along a full-depth descent and a full-width traverse
  and asserts its memory stays under the stated cap.
- `HUDRender --catalog <dir>` renders the two new catalog entries.
- Release screenshots of the HUD at depth and of the open map, recorded with
  `goalq.py visual`.
- Showcase: one streamed scenario under `Sources/SandboxScenarios/Scenarios/`
  shows the depth readout rising during a descent; a test asserts the readout
  passes a stated depth inside its `durationTicks`; the MP4 rendered with
  `CaptureComparison --scenario <id> --out .goal/showcase/<id>.mp4` is in the QA
  evidence by absolute path.

## Result

A streamed run now shows a depth readout (-1 - the character's y) in the play
HUD and opens an explored-world map with spawn and character markers through the
existing map control. Cave Run's display list is unchanged. Two UI catalog
entries, a headless route and the `guide-corridor-descent` showcase readout
were added. Code review, tests and product-owner acceptance passed; QA accepted
the feature with limits.

A delivery gate run failed because the `sanctuary` headless route ended on
`died`: the headless `dig-to-exit` command, issued early in a run, let material
pour into the shaft under the character. The command now keeps clearing the
shaft while the character falls, with tests over several dig ticks and a 1-cell
fall. The feature code is unchanged by this.

Unverified:

- The full checks did not run on the final code before the delivery gate; after
  the rebase onto the level-exit visuals, focused package and hosted tests
  passed (103 of 103).
- The visual check after the rebase covers four screens (Cave Run spawn, deep
  streamed run, open map, sanctuary). Walked-path, map-edge, marker-size and
  showcase-rise criteria rest on the earlier passing check and the unit tests of
  the unchanged feature code.
- Spawn and character markers sit close together on the map at landscape size.
- `dig-to-exit` covers falls of 2 to 20 cells by analysis only, and a main
  thread stall of 31 ticks or more can still make its batches land on one tick
  (`headless-dig-to-exit-timing-independent`, `sanctuary-route-load-flake`).
- No agent viewed the MP4 frames (`ffmpeg` denied); the readout is proven in
  frames before encoding.
- Earlier gate runs also failed under machine load outside this change: two
  streamed-descent P95 budgets at load average 49
  (`streamed-descent-budget-load-flake`) and the unit-test runner self-test
  matching another session's process
  (`checks-run-unit-tests-selftest-cross-session`). A 30 s hosted-test wait
  timed out in two gates; all such waits are now 600 s and other wall-clock
  deadlines remain (`hosted-test-wall-clock-guards`).
- iOS Simulator runtime of the streamed HUD and map; portrait and touch map
  appearance, the MAP button and tap-to-close are covered by tests only.
- Click-to-close and the M key in a real macOS window (the headless route sends
  the M key).
- Frame-time cost of the open map and of the per-frame map update (only the item
  count is tested).
- Physical iPhone ergonomics and performance.
- At landscape size one camera view is about 6 x 4 canvas pixels, so little
  explored area is visible (`streamed-map-local-view`).

Follow-ups: `streamed-map-local-view`, `showcase-frame-export`,
`streamed-descent-budget-load-flake`,
`headless-dig-to-exit-timing-independent`, `hosted-test-wall-clock-guards`,
`published-bundle-task-retention` (a later gate killed the test host: the
dig-to-exit test never yielded and reached 7 GB; it now peaks near 270 MB, the
retention itself is unchanged from main).
