---
id: witch-pose
title: Distance-driven integer witch pose and gait
status: planning
priority: 9
complexity: 7
track: noita
depends: [ragdoll-core]
blocked-by: []
areas: [ragdoll]
runner: claude
group: ""
---

## Why

The prototype walk is timed for 27.5 px/s but `FixtureCharacter` moves 1 cell per tick (240 sub-pixels/s,
FixtureCharacter.swift:178-181), so the prototype cannot be dropped in. The pose must live in SimulationCore
because the ragdoll takes over from it inside the tick.

## Scope

Pure integer `WitchPose` in SimulationCore: `pose(phase, state, facing) -> joints (Q8)`.
- This goal owns the witch's `RagdollRig` data and reference pose; `ragdoll-core` ships the rig type and test
  rigs only. Poses are in the rig's joint order.
- Keyframed forward kinematics plus two-bone IK for the legs, ported from `w36_walk.py`; the run pose is a
  separate set used when speed or a future gait asks for it.
- Phase advances by distance travelled each tick (stride length / 240 sub-pixels), not by time.
- Pose cases for idle, walk, step-up (up to 3 cells), airborne (rising, falling) and levitating.
- Secondary points (hair tip, hem, hat tip) lag the root with fixed integer filters.

### Needed by `ragdoll-publish`

- A tick-input type: dx, dy, grounded before and after, vertical direction, levitating, facing.
  `FixtureCharacter` has no facing, step-up or levitating field.
- Derivation rules: step-up is grounded before and after with a rise of 1 to 3 cells; levitating is airborne with
  energy spent this tick; facing is the last nonzero horizontal input, kept when idle, right by default.
- A value that owns phase and filter state (for example `WitchMotion`) with `advance` and `reset`, an integer
  phase and a defined wrap.
- One owner for hair tip, hem and hat tip: either these filters or free ragdoll joints. State which joints are
  driven and which are free.
- Stable joint names, at least root, hat and wand tip.
- Posing writes into a caller-owned buffer (no allocation each tick).

## Acceptance

- Foot lock: at 1 cell per tick the planted foot moves with the ground within 1 Q8 unit per tick.
- The pose cycle loops seamlessly (pose at phase 0 equals phase 1).
- Legs never stretch past thigh plus shin (clamped IK), checked over all phases and states.
- Deterministic replay test; no floats in the new code.
- A test for each derivation rule and for `reset`.
