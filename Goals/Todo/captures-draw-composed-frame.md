---
id: captures-draw-composed-frame
title: Videos and capture tools show the picture the game draws
status: todo
priority: 20
complexity: 7
track: tooling
depends: [render-graph-composed-frame]
blocked-by: []
areas: [capture-tools, rendering, tests-infra, app-host]
runner: claude
---

## Why

Showcase videos are how the project owner judges a change, but they are not
drawn by the code that draws the game. `FixturePixels.rasterize` and
`rasterizeFromRenderFrame` are two further complete versions of the world
picture, used only by capture tools, benchmarks and tests. They differ from the
game:

- creatures are plain shaded shapes, not what the player sees;
- every captured frame starts creature animation tracking afresh, so attacks and
  deaths do not play as in the game;
- the unloaded fill is painted after lighting instead of before;
- the cave capture of the merge report leaves out creatures and the exit line,
  and draws the witch idle.

`ParityTest` exists only to keep these versions equal to each other.

The project owner settled the decisions below. Videos may look different after
this goal; the game does not change.

## Scope

### 1. Captures use the composed frame

`Sources/CaptureComparison` (`ScenarioRender`, `LitScene`, and the captures in
`main.swift`, including the before and after world video of the merge report) and
`Sources/CaptureProjectile` draw through the one `RenderGraph` call and its CPU
finishing function.

- Scenario videos keep their ambient light (0.5), captions, sizes and timing.
- A capture updates the creature animation tracking on every tick, not only on
  captured frames, so attacks and deaths play as in the game.
- Shimmer follows the simulation tick, as in the game, not the number of the
  video frame.
- The world video shows creatures, pickups, the exit line and the witch's real
  pose. The command and its options stay the same.
- If `beacon-run-removal` has merged, there is no Beacon capture to move.

### 2. Deletions

- `FixturePixels.rasterize` (both forms, with `CellScene`) and
  `rasterizeFromRenderFrame`, and every helper only they used.
- `LitScene` and the parts of `ScenarioRender` that combined layers, light and
  the witch by hand.
- `ParityTest.swift`. Read each test first; one that checks a drawing or light
  rule moves to the tests of the module that owns the rule.
- Any `.windingUp` filter still in the tests. A creature that winds up needs no
  rule of its own: one path draws it.

### 3. What stays

- A picture of materials only, without creatures, witch or light, for
  `SimBenchmark` and `AppleHost/TestWatch.swift`. `TestWatch` keeps drawing its
  own simple creature boxes over it.
- `rasterizeChunk`, `cellColor`, `applyBlastFlash`, the light functions and other
  `FixturePixels` parts that `RenderGraph`, the finishing function or the
  benchmarks use.

### 4. Tests

- About 20 test files call the old rasterizers (`grep -rln
  'FixturePixels.rasterize' Tests AppleHostTests`). A test of a drawing rule goes
  through the composed frame and keeps its assertion. A test that only compares
  two rasterizers is deleted.
- Pinned capture pictures are recorded again. Open the new pictures before
  pinning them; `## Result` says for each why it changed.

### 5. Docs and goals

- Bring up to date where they name the old rasterizers: PLAN.md,
  `docs/interfaces/debris-particles.md`, `snapshots-digest.md`,
  `world-streaming.md`, `cave-world-and-cave-run.md`, `host-and-input.md` and
  `ragdoll.md`.
- Open goals that name deleted code (`grep -rlE
  'rasterizeFromRenderFrame|FixturePixels.rasterize\b|ParityTest|LitScene' Goals/`;
  today `streamed-biome-ambient-light` and `emissive-light-merging`) name the new
  place instead. Leave a goal another pass has claimed alone and say so in
  `## Result`.

### Non-goals

- Any change to what the game shows, or to scenarios and their fingerprints.
- The HUD in videos, and lighting videos on the GPU.

## Acceptance

- [ ] `grep -rnE 'FixturePixels\.rasterize\(|rasterizeFromRenderFrame|CellScene|LitScene|ParityTest' Sources AppleHost AppleHostTests Tests docs PLAN.md`
      returns nothing.
- [ ] `grep -rn 'windingUp' Tests/GamePresentationTests` shows no filter that
      leaves a winding-up creature out of a drawing test.
- [ ] A test draws one scenario moment with the capture tool's code and with the
      game's `RenderFrame` and composed frame, lit the same way, and the pictures are identical. It
      covers a creature that attacks, one that winds up, one that dies, a pickup,
      a projectile and the witch.
- [ ] A test shows that a capture taken every second tick has the same creature
      animation as one taken every tick, on the frames both hold.
- [ ] Every declaration that `render-graph-composed-frame` left public only for
      the capture tools is private again.
- [ ] `TestWatch` and `SimBenchmark` build and run, and the benchmark's materials
      picture is byte-identical to before.
- [ ] Every scenario video renders. At least five are opened and compared with
      the old ones, including a dark one, a fight and a streamed one; the MP4
      paths are in the QA evidence with a list of what looks different.
- [ ] The merge report's world video renders for the commit before this goal and
      for this goal, and shows creatures and the exit line in the second.
- [ ] The time to render all scenario videos is recorded before and after.
- [ ] `## Result` lists every deleted test with its reason; no other assertion is
      weakened.
- [ ] Digest pins and `Tests/ScenarioFingerprints/` are unchanged.
- [ ] `scripts/checks.sh <worktree> --quick` and `--full` pass; the macOS and iOS
      builds succeed with no new warning.
- [ ] No new showcase scenario: the existing videos show the change.

## Result

Written at delivery.
