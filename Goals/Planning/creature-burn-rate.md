---
id: creature-burn-rate
title: Decide how fast a burning creature loses health
status: planning
priority: 41
epic: creatures
depends: []
blocked-by: []
areas: [sim-rules, entities]
runner: claude
---

## Why

A burning creature loses 1 health every tick (status damage in
`Sources/SimulationCore/Session/Creature.swift`, potency 1, pinned by
`Tests/SimulationCoreTests/CreatureDefensesTests.swift`), which is 60 per second.
The burning witch loses 5 per second. Ordinary creatures have 2 to 8 health, so
they die in under a fifth of a second: the player rarely sees one burn, and fire
rarely travels with it.

## Question for the project owner

How fast should creatures burn?

- A: keep it. Catching fire is near-instant death.
- B (recommended): 1 health every quarter second. Ordinary creatures still die
  from one ignition, within about 2 seconds, and worms survive one.
- C: 1 health every half second. Tougher ordinary creatures survive one
  ignition too.

The figures are worked out from the code (burning lasts 2 seconds), not tried in
play.

## Scope idea

Change only the creature burn rate and what follows from it (tests, rules
version, replay goldens, scenario fingerprints). If the answer is A, drop this
goal. It blocks neither `burning-body-ignites` nor `creature-status-cues`.

## Acceptance

- The project owner has chosen A, B or C.
- For B or C, a test pins the ticks between two points of creature burn damage,
  and the witch's rate is unchanged.
