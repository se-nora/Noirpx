---
id: liquid-horizontal-velocity
title: Horizontal velocity state and swept movement for water
status: todo
priority: 7
track: sim-engine
depends: [material-velocity-pressure]
blocked-by: []
areas: [sim-engine, sim-rules, persistence-core]
---

## Why

Pillar 1. Motion storage is vertical only, so no liquid can be thrown sideways. This is
the state and movement foundation for `liquid-pressure-squirt`.

## Scope

- Add per-cell horizontal Q8 velocity and travel remainder (signed Int32 each) to
  `SimulationChunk`, `MaterialMotionState`, `ChunkSnapshot` and snapshot lookup, sharing
  copy-on-write storage like the vertical fields.
- Water only, capped at 768 Q8 (3 cells/tick) either way. Each tick apply vertical motion
  as today, then a horizontal sweep checking every intermediate cell; a blocked sweep
  stops at the last clear cell and zeroes horizontal motion. Supported water loses
  horizontal speed by a named friction constant; airborne water keeps it.
- Fields follow the same transfer and reset rules as vertical motion, including the
  repaint-same-material rule and the transformed-destination guard.
- Persist both fields (Cave Run and Beacon Run layouts), bump format, rules and digest
  versions, and validate ranges. Reject older saves without migration.
- Files: `MaterialVelocityResolver.swift`, `MaterialMotionState.swift`, `Simulation.swift`,
  `ChunkSnapshot.swift`, `SimulationSnapshot.swift`, `SaveCodec.swift`,
  `CaveRun.swift` (`restore`), `docs/interfaces/`, tests.
- Non-goals: anything that creates horizontal velocity during play, other materials,
  `ResidentSimulation`, UI, renderer.

## Acceptance

- With no horizontal velocity set, material positions match the previous rules tick for
  tick in the `SimBenchmark` scenes (compare cells; digests change by version).
- Tests: a water cell given horizontal velocity in air travels the expected cells per
  tick, stops before a wall, never exceeds 768 Q8, and stops at a frozen-chunk edge.
- A cell moves at most once per tick after combined vertical and horizontal travel and is
  marked moved at its destination.
- Encode, decode and `CaveRun.restore` preserve both fields; out-of-range and
  non-water values are rejected with `SaveError.invalidMotionState`; a canonical digest
  byte test covers field order.
- Full Release suite passes; `SimBenchmark --motion-10k` p95 at most 8 ms, with storage
  bytes and machine load reported.

## Result
