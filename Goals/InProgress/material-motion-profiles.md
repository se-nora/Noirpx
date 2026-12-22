---
id: material-motion-profiles
title: Declare material motion bounds once
status: inprogress
priority: 47
complexity: 5
runner: claude
track: noita
depends: [material-property-catalog]
blocked-by: []
areas: [sim-rules, persistence-core]
---

## Why
PLAN.md pillar 1 (a living material world that data extends). `MaterialVelocityResolver.resolve` (`Sources/SimulationCore/Materials/MaterialVelocityResolver.swift`, lines 21-37) and `SaveCodec.isValidMotion` (`Sources/SimulationCore/Persistence/SaveCodec.swift`, lines 46-55) each switch on material for the same numbers: gravity sign, terminal velocity (sand -512, water -768, steam 1024 Q8) and step cap (2, 3, 4). They can drift apart, and a new moving material needs both edits.

## Scope
Declare a motion profile in `MaterialProperties` (gravity direction, terminal velocity Q8, maximum steps per tick; absent for materials without motion state) with rows in `MaterialCatalog.swift`. `MaterialVelocityResolver` and `SaveCodec.isValidMotion` read it; the validity range is derived from the profile (zero to the terminal value on the gravity side), and the shared remainder bound (-255...255) becomes one named constant. Steam's heat and condensation handling in the resolver stays in place: it is behavior, not a bound.

Non-goals: a save format or `rulesVersion` change, new motion values, horizontal velocity (`material-horizontal-velocity` changes the clamp semantics and adds horizontal bounds on top of this profile and should land after it).

## Acceptance
- Neither file switches on material for motion bounds: `grep -n "case .sand\|case .water\|case .steam" Sources/SimulationCore/Materials/MaterialVelocityResolver.swift` and the same on `SaveCodec.swift` show no motion bounds.
- A test iterates every `Material` case and pins gravity, terminal velocity, step cap and accepted save range against values recorded from the current sources (profile materials and the "velocity 0 and remainder 0" rule for all others).
- Existing saves load unchanged (`SaveCodec.rulesVersion` and `formatVersion` untouched); existing digest, phased-digest and replay tests pass unmodified.
