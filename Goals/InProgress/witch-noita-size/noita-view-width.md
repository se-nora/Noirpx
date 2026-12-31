---
id: noita-view-width
title: Show 427 cells across the screen instead of 509
status: inprogress
priority: 8
complexity: 5
epic: graphics
depends: []
blocked-by: []
areas: [rendering, renderer, app-host, streaming]
group: witch-noita-size
runner: claude
---

## Why

PLAN.md pillar 6. Noita's default view is 427 x 242 cells; ours is 509 cells along the long edge, so everything is
drawn about 1.2x smaller. The project owner earlier asked to keep the zoomed-out view
(`fix-input-cell-scale-mismatch`, 0.139.0) and has now chosen Noita's size. Measurements: `witch-noita-size`.

## Scope

- `FixtureViewport.longEdgeCells` 509 becomes 427, in Cave Run, Streamed Run and the sandbox.
- The same number is written out elsewhere: `StreamedRun.viewEdgeCells`, `CameraController.swift`,
  `SandboxValidation.longEdgeRange`, the two streamed scenarios with `cameraLongEdgeCells: 509`, and
  `SimBenchmark`'s streaming cameras. Derive them from one constant where the module boundary allows
  (`SimulationCore` must not import presentation code); where it does not, a test pins them equal.
- Check what depends on the visible area: pointer to cell mapping, camera clamping at world edges, streamed residency
  and pre-generation around the focus, light tile limits, spatial audio range, and touch aiming.
- Correct "World scale: Noita versus Noirpx" in `PLAN.md`: one Noita screen is 427 x 242 cells, not 320 x 180, so the
  base map is about 84 screens wide and 102 tall. Update the current-state 509 figures in `PLAN.md`, `README.md` and
  `docs/interfaces/`. Dated benchmark results keep theirs.
- Out of scope: a zoom setting, zoom effects (`camera-zoom-effects`), HUD size, her body.

## Acceptance

- A 1920 x 1080 drawable shows 427 x 240 or 241 cells at about 4.5 pixels per cell.
- `git grep -nw 509` finds only dated measurements, history and unrelated numbers; `## Result` lists what is left.
- Pointer tests pass at the new scale: painting and aiming hit the cell under the pointer at the centre and all four
  corners.
- The streamed run shows no unloaded chunk while falling at full speed in the existing priority benchmark.
- Frame time at 1920 x 1080 is no worse than before in the existing render benchmark.
- Captures of Cave Run, Streamed Run and the sandbox, before and after with the same seed, were looked at.
- Changed fingerprints are recorded as intended.
- One of the streamed scenarios at the new default width is the showcase; its MP4 path is part of the QA evidence.

## Result

The default view shows 427 world cells across instead of 509, so a cell is drawn as large as in Noita (4.5 px at
1920 x 1080) and the world looks about 1.19 times larger in Cave Run and the Streamed Run. The view fills the drawable
along its limiting axis in every window shape. The witch keeps her 5 x 9 body; `larger-witch-body` makes her larger.

What a player notices:

- Less of the cave is visible at once. Some HUD rows moved by about 1 px.
- Existing Streamed Run saves are refused as coming from another game version; the files are kept, not marked damaged
  (streamed save format 9).
- App sandbox scenes set their own cameras and look unchanged.

Evidence:

- Pointer and aim: viewport tests at the centre and four corners, for 1920 x 1080, 2048 x 1536, 2560 x 1600 and
  1170 x 2532 drawables.
- Streaming: the priority benchmark falls at full speed at 427 x 240 with 0 missing visible or simulated ticks,
  also after the rebase onto 0.483.1.
- Captures of Cave Run (seed 42), Streamed Run (seed 7), the sanctuary (seed 1) and a sandbox scene before and after,
  plus Cave Run at 600 x 1000, 844 x 390 and 3440 x 1440: no bars, cut-off HUD or missing terrain. The before pictures
  are from 0.476.4 and the after pictures from 0.480.1, so other changes from `main` are in them too, and some Cave Run
  flames differ. The default-width
  sandbox comparison uses the streamed biome-transition scenario.
- After the rebase onto 0.483.1 the title, Cave Run (seed 42, also at 600 x 1000 and 3440 x 1440), Streamed Run (seed
  7), the sanctuary (seed 1) and a sandbox scene were captured again: the world fills every frame and the HUD is
  complete.
- 13 end-state fingerprints moved because the narrower view loads fewer chunks: 12 `streamed-*` and
  `guide-corridor-descent`. No authored cave scenario moved.
- Showcase: `streamed-biome-transition`. Its claim is narrower, matching what the smaller view can show
  (`upperBiomeHiddenTicks = 73...122`).
- Daily worlds: the streamed world, presentation, hosted run and renderer tests ran with the start seeds of four days,
  2026-12-31 to 2027-01-03. The first three are green. The world of 2027-01-03 (seed 3643178617114598178) has two
  failures that `main` has too, with the same messages. In the Streamed Run it has no floor under the start, so the witch
  falls when the run begins (`testSpawnOnPadInsideSpawnRoomAndResident`). In Cave Run
  `testExitBandMarkerInFollowCameraRunLiesUnderTheHUD` fails; the cause is not known yet.
  `daily-world-january-3-failures` is to fix both. A third test, `testSecondRunStartGetsFreshTracker`, failed there only
  at 427 cells: its fixed 60 ticks ran on into her fall, when the camera had started to move. The test now restarts the
  run as soon as the camera has been still for 31 ticks, and passes.
- `StreamedRunSaveResumeTests` plays its script in the first band whose gallery can carry it, because some worlds' band 0
  gallery cannot. It now also fails if a painted chunk is lost or regenerated on the way. It passes in 11 worlds, among
  them the six that failed before the change.

Frame time, lighting pass only (509 x 286 against 427 x 240, five alternating pairs, load 100 to 114 on 8 cores, bundles
built before the last rebase): consecutive GPU medians went from 5.23 to 4.21 ms in the cave and from 15.88 to 15.24 ms
with lava; the CPU light map and mask medians did not rise. The cave median with variants interleaved rose from 6.45 to
9.20 ms, above the spread of the earlier runs; the all-lights comparison kernel rose the same way (6.52 to 9.13). Over
all 150 of these samples the minimum (4.32 to 3.49), lower quartile (5.11 to 4.52), upper quartile (10.74 to 9.39) and
maximum (13.34 to 11.44) fell. Fewer samples took 10 ms or more (44 to 5), but more took 8 to 10 ms (10 to 68), which
moves the median. The cause is not known; `PLAN.md` records the same uneven timing as unexplained. The consecutive
median is the figure this benchmark is judged by.

Not verified:

- Whole-frame time, and any performance on an iPhone.
- Touch input on an iOS device or simulator, and pointer and aim in a live window.
- A windowed launch of the final code; the captures come from the headless Release app.
- Window shapes wider than about 3.3 to 1.
- The showcase video and lighting timings on the current code: they were made before the rebase onto 0.483.1, which
  changed cave and streamed world generation.

Known limits:

- Fewer views along a gallery show their band's pockets, because a view covers less ground. Share of 427 x 267 views at
  the floors 64, 10, 64, 64, 64, 64, 10, 32 for bands 0 to 7, over 200 worlds of 38 views per band: 97, 73, 86, 86, 86,
  86, 91 and 88 %. The same worlds give 100, 88, 98, 98, 98, 98, 98 and 98 % for the 509 x 318 view. In band 1, 49 of the
  200 worlds have fewer than two thirds of their views at 10 cells, and 5.1 % of its views show no pocket at all (1.3 %
  at 509 x 318), never more than two in a row.
  `testGalleryViewsShowTheirBandsPockets` therefore asks for at least half of the views in every world, with 7 cells
  instead of 10 in band 1 (the same density in the smaller view); all 200 worlds meet that, the lowest at 63 %.
  `streamed-pocket-readability-spike` should use the 427-cell counts.
- The sanctuary shop panel's keep-clear area has no spare margin, so the room's outer wall can sit under the panel.

Remaining uses of 509, all intended: dated measurements and history in `PLAN.md`; deliberate frame sizes in the
`LightTileLists`, `LightingMetal`, `UnloadedChunkFill`, `WitchLayer` and `WitchLayerTiming` tests; unrelated numbers in
`WorldMapTests`, audio manifests and binary files (audio and `docs/screenshots/shaft.png`); row numbers in
`docs/test-suite-audit/*.tsv`; history in `Goals/`.
