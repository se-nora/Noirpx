---
id: material-horizontal-velocity
title: Horizontal velocity, overspeed and air drag for sand and water
status: todo
priority: 26
complexity: 9
track: sim-engine
depends: [material-velocity-pressure, material-motion-profiles, beacon-run-removal]
blocked-by: []
areas: [sim-engine, sim-rules, persistence-core]
runner: claude
---

## Why

Pillar 1. Motion storage is vertical only and clamped at terminal velocity, so nothing can
be thrown sideways or pushed faster than it falls. This is the state and movement
foundation for `velocity-pressure-spread` and `liquid-pressure-squirt`.

## Scope

- Add per-cell horizontal Q8 velocity and travel remainder (signed Int32 each) to
  `SimulationChunk`, `MaterialMotionState`, `ChunkSnapshot` and snapshot lookup, sharing
  copy-on-write storage like the vertical fields. Sand and water only.
- Terminal velocity (sand 512, water 768, steam 1024 Q8) becomes the speed gravity can
  reach, not a clamp. Velocity set from elsewhere may exceed it, up to a hard cap of 2048 Q8
  (8 cells/tick, named constant) on each axis. The cap bounds sweep cost and save ranges.
- Air drag: vertical speed above terminal loses a named amount per tick (start at 32 Q8)
  until exactly at terminal, never below, and gravity adds nothing while above it. Airborne
  horizontal speed above the material's terminal decays at that same rate; below it,
  airborne horizontal speed is kept. Supported cells lose horizontal speed by a named
  friction constant down to zero. Drag uses integer arithmetic and no RNG.
- Each tick apply vertical motion as today, then a horizontal sweep checking every
  intermediate cell; a blocked sweep stops at the last clear cell and zeroes that axis.
- Fields follow the same transfer and reset rules as vertical motion, including the
  repaint-same-material rule and the transformed-destination guard.
- Persist both fields (every run save layout that stores motion), bump format, rules and digest
  versions, and validate ranges against the hard cap (`SaveCodec.isValidMotion` rejects
  anything above terminal today). Vertical signs stay as now: sand and water non-positive,
  steam non-negative. Reject older saves without migration.
- Files: `MaterialVelocityResolver.swift`, `MaterialMotionState.swift`, `Simulation.swift`,
  `ChunkSnapshot.swift`, `SimulationSnapshot.swift`, `SaveCodec.swift`,
  `CaveRun.swift` (`restore`), `docs/interfaces/`, tests.
- Non-goals: anything that creates horizontal velocity or overspeed during play (the two
  goals above do; explosions are a later goal), upward launch of sand or water, other
  materials, `ResidentSimulation`, UI, renderer.

## Acceptance

- With no horizontal velocity or overspeed set, material positions match the previous rules
  tick for tick in the `SimBenchmark` scenes (compare cells; digests change by version).
- Tests for sand and water: a cell given horizontal velocity in air travels the expected
  cells per tick, stops before a wall, never exceeds 2048 Q8, and stops at a frozen-chunk
  edge; a supported cell comes to rest.
- Tests for sand, water and steam: a cell set to 2048 Q8 vertically slows by the drag
  constant each tick to exactly terminal, then stays there; its sweep never skips a cell.
- A cell moves at most once per tick after combined vertical and horizontal travel and is
  marked moved at its destination.
- Encode, decode and `CaveRun.restore` preserve both fields and overspeed values; values
  above the cap, of the wrong sign, or on unsupported materials are rejected with
  `SaveError.invalidMotionState`; a canonical digest byte test covers field order.
- Full Release suite passes; `SimBenchmark --motion-10k` p95 at most 8 ms, with storage
  bytes and machine load reported.

## Result
