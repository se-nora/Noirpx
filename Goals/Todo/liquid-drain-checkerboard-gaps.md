---
id: liquid-drain-checkerboard-gaps
title: Drained liquid leaves a checkerboard of gaps that never refills
status: todo
priority: 10
complexity: 5
epic: materials
depends: [character-liquid-coupling]
blocked-by: []
areas: [sim-rules, sim-engine]
runner: claude
refinement-costs: 8.87
refinement-costs-architect: 3.14
refinement-costs-manager: 5.31
refinement-costs-po: 0.42
---
## Why

Water that is drained or breached stays riddled with a checkerboard of empty
cells that spreads through the pool and never fills, so it does not read as a
liquid (PLAN.md pillar 1, believable materials). The player sees pools stay
solid and gaps close while water drains. It shows in the
`liquid-current-carry` showcase, left of its drain.

## Scope

Cause, from reading and tracing the code (not measured; confirm it with a
failing test first):

- A resting water cell gains 128 of the 256 Q8 it needs to move one cell. With
  empty below, it stores motion for that tick and neither moves nor takes the
  hole (`MaterialVelocityResolver`, the `requestedSteps == 0` path).
- Rows run bottom-up, so on the next tick the hole's own row acts first. A side
  neighbour moves horizontally into the hole, and the water waiting above is
  blocked and loses its motion. The hole walks along its row and never rises; a
  drain makes a stream of such holes.

Change (chosen direction; if the failing test disproves the cause, the
delivery architect revises it):

- Water may not move horizontally into an empty cell when the cell above that
  target is water the pass may visit (frozen water reserves nothing). The hole
  then rises out of the pool. Water only: a hook in
  `LiquidMovementBehavior.swift` that `WaterBehavior` turns on, with the same
  number of random draws per call, no new state and no longer reach.
- Bump `SaveCodec.rulesVersion` and its pinned tests. Update the water rule in
  `docs/interfaces/core-grid-commands.md`.
- Before changing the rule, record on main: water cells drained in 40 ticks
  from the side-drain box below, and the ticks a tall water block in a walled
  basin takes to reach a stated levelness (tallest minus shortest column).
- Healing wins over pour speed (product decision). If either figure gets more
  than 2x worse, still deliver, report both in Result, and add a Planning goal
  for pour speed.
- Order: land before `phased-liquid-seam-bias`, whose levelling figures depend
  on these rules. It is a separate cause; whichever lands second re-records
  goldens.
- `liquid-u-tube-leveling` has a different cause (no rule lifts water to a
  connected lower surface). `material-horizontal-velocity` must keep this
  reservation when it adds sideways travel.

Out of scope: falling on the first tick (it lets an open column release only
one cell per tick), retuning pour speed, visit order and tile phases, sand,
steam, other liquids, pressure or levelling rules, the flow field, character
coupling, new materials, new flow or coupling constants.

## Acceptance

A buried hole is an empty cell with water on all four sides and at least 3
water cells anywhere above it in its column. This leaves out the free surface,
where sideways moves can leave short-lived gaps.

- [ ] Closed box, one water cell erased with `d` water cells above it: the hole
  leaves its row and reaches the surface within `d + 2` ticks, plus 1 for each
  y multiple of 64 it crosses. Covered inside one tile, across x and y 32,
  across x and y 64, and at negative coordinates. Fails on main, where the hole
  is still in its row after 100 ticks.
- [ ] Side drain: erasing one side column of a walled 59x31 water box for 40
  ticks, then stopping, buried holes reach 0 within 300 ticks (an estimate; a
  different cap needs a measured reason) and stay 0 for 300 more. Fails on
  main. Water count changes only by the erased cells.
- [ ] No stall: with the drain kept open the box falls to at most 10 percent of
  its water, and the tall block reaches the levelness main reaches. Tests pin
  tick caps taken from the measured figures; needing more than 10x main's ticks
  is a failed fix.
- [ ] Water still enters a hole with air above, under a rock roof, and under a
  frozen chunk's water. Free-fall positions are unchanged.
- [ ] Digests match for 1, 2 and 4 workers, and a save taken mid-drain resumes
  identically.
- [ ] Drain count and levelling ticks, before and after, are in Result.
- [ ] A new time-boxed scenario (suggested id `water-drain-settle`) drains a
  pool through an opening, then closes it. A test shows water left the pool and
  no buried hole remains at the last tick. QA opens mid-drain and final frames
  of its MP4 and says whether a lattice remains and whether the slower flow
  reads as water or as syrup.
- [ ] `liquid-current-carry` still carries the hopping player downstream with
  no move input. Its push may rely on the sideways hole movement this removes
  (unmeasured): the scene or its duration may be retuned, the coupling may not,
  and old and new carry distances are reported. If no retune restores any
  carry, Result says so with the flow figures for
  `liquid-flow-subchunk-resolution`; no push is invented.
- [ ] Every moved replay golden and scenario fingerprint is re-recorded with a
  stated reason.

## Result
