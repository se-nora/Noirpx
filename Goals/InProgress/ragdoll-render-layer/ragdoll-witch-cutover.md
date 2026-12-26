---
id: ragdoll-witch-cutover
title: Draw the witch in the app and captures and remove the flat block
status: inprogress
priority: 9
complexity: 8
track: noita
depends: [ragdoll-witch-raster, player-mark-single-draw, ragdoll-publish, particle-layer-blend-dedupe,
  blast-flash-ring-single-blend]
blocked-by: []
areas: [rendering, renderer, capture-tools]
runner: claude
group: ragdoll-render-layer
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation): the player becomes a walking witch, lit by the cave's
light, in the app and in every captured video.

## Scope

- One merge switches the app, the CPU path and the capture tool together: no merge may leave the player undrawn or
  drawn twice.
- The world composites at one pixel per cell and renders at about 4 to 8 pixels per cell (below 4 on a 1920 px
  drawable), so the witch is her own small layer, not a full 4x layer. The HUD texture is the precedent for a
  texture sampled by UV.
- Metal: upload the buffer as a small texture and sample it in `fragmentMain` before `noirpxLit` by a world-rect
  uniform, nearest filtering, light map sampled linearly.
- CPU and capture: composite after the nearest upscale, sampling the sprite and the light map at output pixel
  centres, with `base * clamp(ambient + light, 0, 1)` and bilinear, clamp-to-edge light. The capture tool's
  lighting step must hand back the light map.
- Glow pixels get the same self-light floor as emitting cells (0.5).
- Draw order: she keeps the block's place. Creatures, projectiles, particles, blast flash, exit marker and HUD
  stay in front of her. Hazard marks stay whole cells, are drawn over her, and are placed from the published
  frame, not `camera.targetCenter`.
- Placement uses `LightingPass.projectionCamera` and the same previous frame and alpha as the camera. One function
  yields the blended witch joints; sprite placement uses it and later light goals reuse it.
- Every capture entry point draws her exactly once, including those with a bare `FixtureCharacter` and no
  published pose (`CaptureComparison/main.swift` `--ref` drivers, `ScenarioRender.renderFrame`); they use the
  idle pose. A `--ref` path already retired needs nothing.
- Update the PLAN.md entry saying only creatures and projectiles are drawn between ticks.
- `WitchRasterizer`'s shapes may be tuned here, with its pinned pictures re-recorded, where she does not read at
  game scale. Known weak points: the very short wand shaft, standing legs that read as one, a falling pose close
  to the running one, and a lying outline that reaches 2 sub-pixels into the floor (lift her or record the overlap
  as accepted).
- Non-goals: detached hat, wand light, body shadow, interpolated capture, linear world light in captures,
  reshaping the hazard marks.

## Acceptance

- Sprite pixels differ by at most 2/255 between Metal and CPU at equal ambient and an integer scale, in a lit
  scene and a dark one.
- `grep -rn e6e2b4 Sources` finds nothing and no test expects the block colour as the player.
- A creature, a projectile, a particle, a blast flash and the exit marker over her each appear in front, in Metal
  and CPU.
- Hazard marks stay on the same cells and are visible over the sprite in both run types; their black or white
  choice may change. Tests that assert the flat block's pixels are rewritten; no mark-cell assertion changes its
  cells.
- Moving 4 cells per tick, at alpha 0.5 she is at the midpoint; her screen position stays consistent while the
  camera follows at alphas 0 to 1; a new run or teleport draws her without a blend.
- Sprite buffer and textures are reused (no per-frame or full-viewport allocation); the median Release CPU time of
  rasterisation plus coverage is at most 0.1 ms and is recorded.
- She appears exactly once in cave, streamed, sanctuary, paused and died states (`scripts/noirpx-headless goto`)
  and in sandbox scenes.
- At default zoom in a lit cave, hat, face, body, legs and wand are distinguishable; left and right facing read
  differently and facing holds when she stops. She can be picked out against rock, fire or lava, and water.
- At 4 output pixels per cell and larger her outline is unbroken; what drops out below that is recorded.
- Idle feet meet the ground with no gap or sinking, and the body stays centred on the 5x9 hit box.
- In a dark cave at the game's ambient, a capture beside today's block shows she can still be located. If she
  cannot, do not brighten the body: end the pass BLOCKED with that question for the project owner and both
  captures.
- The pass watches the running app and records how creature and projectile motion looks against the witch, and how
  she looks in water, smoke and fire (including a fully burning box under the marks).
- Showcase scenario `witch-walk-step-jump`: she walks, steps up and jumps through a lit cave stretch and then a
  dark one; legs alternate without obvious foot sliding, step-up does not pop, and rise and fall differ from idle.
  The rendered MP4 path is part of the QA evidence, and `## Result` names one lit and one dark still. Captures use
  ambient 0.5, so darkness is judged in the app; `ragdoll-wand-light` adds per-scenario ambient.
- A sheet of idle, run phases, rise, fall, levitate and lying, in both facings, rasterised from real
  `witch-pose` and ragdoll output, at 1x and enlarged, over a lit and a dark cave colour, is part of the QA
  evidence.
- `scripts/checks.sh --full` passes.

## Result

The app (Metal) and the capture tools now draw the witch in her published pose, and the flat block is gone. A new
`WitchLayer` draws her and computes what is in front of her (creatures, projectiles, particles, blast flash, exit marker,
hazard marks). Simulation rules, digest and save format are unchanged. New showcase scenario: `witch-walk-step-jump`.

Evidence (paths are in the goal worktree and are pruned with it):

- Showcase: `/Users/nora/Noirpx-worktrees/ragdoll-witch-cutover/.goal/showcase/witch-walk-step-jump.mp4`. Lit still
  `.goal/showcase/witch-walk-step-jump.frame-12.png`, dark still `.goal/showcase/witch-walk-step-jump.frame-53.png`.
  Frames seen as stills (`.goal/showcase/frames-sheet.png`): idle with boots together; legs alternate while running; the
  feet rise over consecutive frames at the step; rise and fall poses differ from idle; she crouches on landing. Foot
  sliding and step-up pop are checked by tests, not judged by eye.
- Sheet: `.goal/witch-sheet/lit.png` and `.goal/witch-sheet/dark.png`.
- Cost: median 29.8 us, p95 31.8 us for drawing plus coverage, by
  `NOIRPX_BENCHMARK=1 python3 scripts/run-unit-tests.py --filter WitchLayerTimingTests --scratch-path .build`.
- Below 4 output pixels per cell, outline texels drop (every 2nd at scale 2, 4th at 3, 8th at 3.5, per axis); none drop
  from 4 to 8.
- Other rasterise callers: `CaptureProjectile` draws its own frames; `FixturePixels.rgba` and `StreamingBenchmark`,
  `SimBenchmark` and `AllocationBenchmark` time the raster only; `MetalRenderer` rasterises per chunk; `HUDRender` draws
  the HUD only.
- Dark cave: she can be located next to the old block (`.goal/baseline/a-cave-lit/dark-cave-after-walk.png` against
  `build/launch/a13-dark/dark-after-walk.png`), but she is much less prominent than the block was.

Seen in the running app. All of it was judged from headless stills; nothing was watched live.

- Facing: right when idle or stopped after walking right, left while walking left and after stopping; feet on the ground;
  hat, face, body, legs and wand distinguishable at default zoom.
- Water: she is fully visible and readable standing in water; landing sand is drawn in front of her.
- Fire: at partial contact, hazard marks (black, white or cream cells) and flames cover her lower legs and front, and hat,
  face, robe and wand stay visible. With fire painted over her whole box (`build/launch/a14d/run3/witch-fire-1.png` and
  `witch-fire-2.png`), the marks hide the whole figure: only her boot soles show below them, so hat, face, body, wand and
  facing cannot be read while the whole box burns. The red ring in those captures is the brush outline.
- Smoke: the simulation has no smoke material. Steam appeared in one scene (`build/launch/v3-fire-lava/f2.png`), but no
  still shows it overlapping her.
- Creature: a flat grey crawler about a quarter of her height walked up to her side; she stayed distinct. No still shows
  it overlapping her.
- Projectile: small red bolts moved along the ground near her feet; no still shows one crossing her. The draw order is
  covered by tests.

Limits:

- She is small and dim, much less visible than the old block.
- No witch is visible on the streamed death screen; the run-summary panel covers the middle of the view.
- The dark half of the showcase looks as bright as the lit half, because captures use ambient 0.5.
- The lying pose overlaps the floor by 2 sub-pixels (accepted, `docs/interfaces/ragdoll.md`).
- Body centring passes exactly at its limit, and only with the satchel colours counted as body.
- The empty-cell comparison in the tests skips a 20x20 window around her.
- `docs/interfaces/beacon-run.md:44-54` was already stale on main and is not changed here.

Unverified: iOS and iPhone appearance and performance, motion smoothness in a real window, and the owner's judgement of
how she looks. Follow-up idea: `Goals/Planning/witch-silhouette-readability.md`.

Delivery: at the project owner's request this was merged on `scripts/checks.sh --quick` (with the warning gate) only.
`--full` (hosted tests, slow tier, ThreadSanitizer replay gate) did not run on the merged tree; it last passed on an
older `main` base. The last code review and visual check predate the rebase and were not repeated.
