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
