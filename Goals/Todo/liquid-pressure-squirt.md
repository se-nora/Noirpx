---
id: liquid-pressure-squirt
title: Water squirts from openings under a deep column
status: todo
priority: 28
complexity: 6
track: sim-engine
depends: [material-horizontal-velocity]
blocked-by: []
areas: [sim-engine, sim-rules]
runner: claude
---

## Why

Pillar 1. Deep water seeps out of an opening at walking pace; a breached tank should
shoot sideways.

## Scope

- Resting water has zero velocity, so use hydrostatic head: the number of contiguous
  water cells directly above, capped at 256, from grid state only (no RNG).
- When water is blocked below and a side cell is empty, set outward horizontal velocity to
  `min(2048, 128 * isqrt(head))` Q8 (integer square root; 2048 is the hard cap from
  `material-horizontal-velocity`). Head above 36 therefore exceeds water's terminal speed of
  768 and slows through air drag. Head below 4 leaves the existing flow unchanged.
  Constants are named.
- Scan the column only for cells with an empty side neighbour, so a still interior pays
  nothing.
- Bump `SaveCodec.rulesVersion`; no new persisted state.
- Files: `MaterialVelocityResolver.swift`, `docs/interfaces/core-grid-commands.md`, tests.
- Non-goals: U-tube levelling (`liquid-u-tube-leveling`), oil and other liquids, powders,
  `ResidentSimulation`, UI, renderer.

## Acceptance

- Scripted scene: a walled water column over a floor 40 cells below, with a one-cell hole
  opened at the column's base. With 36 cells of head, water lands at least twice as far
  from the wall as with 4 cells of head, for seeds 1-5.
- Horizontal velocity at the hole equals the formula and falls as the column drains.
- With 100 cells of head the jet starts above 768 Q8 and then loses speed by the drag
  constant each airborne tick until 768.
- A sealed column is unchanged and gains no horizontal velocity over 300 ticks.
- Water count is conserved every tick.
- Same-seed runs match every tick; a mid-squirt save round-trips and continues identically.
- `LiquidDensityTests`, `LiquidSymmetryTests` and `SteamLiquidInteractionTests` pass.
- A Release scene with a 64x64 full tank draining stays at p95 at most 8 ms, with machine
  load reported.

## Result
