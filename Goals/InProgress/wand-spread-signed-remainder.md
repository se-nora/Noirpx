---
id: wand-spread-signed-remainder
title: Centre wand spread and modifier jitter on the aim
status: inprogress
priority: 36
complexity: 3
track: noita
depends: [wand-part-replay-tests]
blocked-by: []
areas: [spell-system, sim-engine]
runner: claude, opencode
---

## Why

Spells cast with spread are meant to scatter evenly around the aim. In
`Sources/SimulationCore/Spells/WandController.swift` the spread draw takes a
signed remainder, `Int(Int64(bitPattern: rng.next()) % Int64(2 * halfCone + 1))
- halfCone`, so the offset falls in `-3 * halfCone ... +halfCone` instead of
`-halfCone ... +halfCone`: shots lean toward negative x (spread 8 gives
-12 ... 4). The `multicast` and `divide_by` jitter draws have the same fault
and fall in -3 ... 1 instead of -1 ... 1. Found while writing
`WandPartAssemblyReplayTests` (from reading the code; no run has measured the
distribution).

## Scope

- Make the three draws in `WandController` unsigned (or otherwise
  non-negative) before the remainder.
- Keep one RNG draw per spread spell and per jittered copy, so every later
  draw of a seeded run stays where it is.
- Re-record the scenario fingerprints that move, and add or update a showcase
  scenario that shows spread around the aim.

Out of scope: spread values of wands and parts, the aim-offset model (an
x offset in cells), projectile physics, save format.

## Acceptance

- Over many seeded casts with spread `s > 0` the offset stays within
  `-(s / 2) ... +(s / 2)` and reaches both ends; this test fails on current
  `main`.
- `multicast` and `divide_by` jitter takes exactly the values -1, 0 and 1
  around each base offset; this test fails on current `main`.
- The same seed and wand give the same offsets, and the RNG state after a
  cast is the same as before the fix.
- `WandPartAssemblyReplayTests` passes unchanged.
- Moved scenario fingerprints are re-recorded and listed in `## Result`; one
  time-boxed showcase scenario shows the change.
