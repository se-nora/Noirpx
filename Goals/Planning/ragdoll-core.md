---
id: ragdoll-core
title: Integer Verlet ragdoll with swept cell collision
status: planning
priority: 50
complexity: 7
track: noita
depends: []
blocked-by: []
areas: [ragdoll]
runner: claude
group: ""
---

## Why

The player is a flat block today. A cosmetic and later simulated ragdoll needs a deterministic skeleton first.
The Python prototype (look, joint graph, gaits) is in ~/ComfyUI/sprites/witch/pixel; the design and the repo
facts it rests on are in GAME_INTEGRATION.md there. Rigid bodies cannot be reused: `RigidBodyEntity` is
test-only and has no joints; production uses `Simulation.advanceRigidBodies`.

## Scope

New `RagdollBody` in SimulationCore, no wiring into CaveRun or rendering.
- `Math/isqrt`: exact floor integer square root on UInt64, exhaustively tested on small ranges. None exists today.
- Data-defined rig: joint names to indices, rods `(a, b, restLength, stiffness)`, angle limits for knees and
  elbows, per-joint ground radius, attach links that can break (hat worn, wand held). Rest lengths are measured
  from one reference pose, never typed.
- Integer Verlet in Q8 with Int64 rounded division, fixed rod order, no Dictionary iteration, no allocation per
  tick (fixed arrays), no randomness, fixed tick.
- Swept cell collision: supercover (Amanatides-Woo) integer DDA from previous to new joint position and along
  each rod, `cellFloor` (floor division) not truncation, same predicate as the character (`blocksCharacter` plus
  `Simulation.coordinateBounds`); a non-resident chunk reads as blocked.
- Ground friction applied once per step after the solver; push-out from walls.

## Acceptance

- Same seed and inputs give bit-identical joint arrays over 2000 ticks (replay test).
- A fast joint cannot tunnel through a 1-cell wall; a rod across a diagonal corner is stopped.
- Negative coordinates collide correctly (floor division test).
- A tick allocates nothing (meter or test hook as used by `sim-allocation-free-tick`).
- `isqrt` equals the float floor sqrt for every value below 2^20 and for sampled values up to 2^62.
- Rods keep their rest length within 1 Q8 unit after 8 iterations on a hanging body; knees do not bend backwards.
