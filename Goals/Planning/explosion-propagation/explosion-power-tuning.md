---
id: explosion-power-tuning
title: Retune bomb digging and debris retention for falloff blasts
status: planning
priority: 22
complexity: 5
track: noita
depends: [explosion-blast-shape]
blocked-by: []
areas: [sim-rules]
group: explosion-propagation
runner: claude
---

## Why

With distance falloff and absorption the standard bomb (radius 3, power 100, 20 ticks) destroys 227 sand cells where it destroyed 693, and 5 rock cells (179 crumble to sand) where it destroyed 88. Sparser craters also reach the debris-drop rule (debris is lost when the neighbors are full) more often. Digging with explosives is part of PLAN.md pillar 1.

## Scope

Bomb and explosive-spell power values, `ExplosionConstants.swift`, and the debris-drop behavior of blasts. Material hardness values and the blast shape rule stay as they are. Refinement decides the target fraction of the disk that a standard bomb should clear. Also correct two wordings: the blast bullet in `PLAN.md` ("loose rims" should say crumbled rock falls as sand into the crater) and the duration comment in `Sources/SandboxScenarios/Scenarios/ExplosionBlastShape.swift` (the gunpowder pocket is barely visible early, not "seen whole").

## Acceptance

- The Result holds a count table (destroyed, crumbled, debris spawned, debris lost) for the standard bomb in sand and in rock, before and after, with the chosen power values and the reason for them.
- A unit test asserts that a standard bomb in uniform sand clears at least the agreed fraction of the disk, with the fraction named in `ExplosionConstants.swift`.
- A test pins how much debris is lost when the neighbors are full: either less than now, or kept as an intended limit with a test named for that intent.
- The two wordings above match what the captures show.

## Result
