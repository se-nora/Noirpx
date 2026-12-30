---
id: creature-health-thousandths
title: Count creature health in thousandths, like the witch's
status: todo
priority: 21
complexity: 5
epic: creatures
depends: []
blocked-by: []
areas: [entities, sim-rules, persistence-core]
group: creature-burn-rate
runner: claude
---

## Why

Project owner (2026-12-30): "the damage system should be consistent for
everything alive, creatures may have immunities too or modifiers that give them
resistances, creatures may not have unfair disadvantages".

The witch's health is counted in thousandths of a health point
(`PlayerVitals`), a creature's in whole points (`Creature.health`). The witch's
rates, such as 5 health per second while burning (83 thousandths a tick),
cannot be written down for a creature. This is the groundwork for
`shared-status-and-contact-rules`; the player sees nothing new. It serves
PLAN.md's reactive terrain and hostile caves pillars through that goal.

## Scope

- `Sources/SimulationCore/Session/`: creature health, maximum health and armor
  are held in thousandths (`Creature.swift`, and in `CreatureTick.swift` the
  healing, shots, blasts, bites and digest words).
- Species data (`CreatureSpecies`) stays in whole health points and is
  multiplied where it enters a creature. A reader that wants whole points
  rounds up, as `PlayerVitals.displayHealth` does, so a creature with any
  health left is alive and reads at least 1.
- `Sources/Persistence/SaveCodec.swift`: the saved creature fields hold the new
  unit in the same field width. Bump `SaveCodec.rulesVersion`. No migration of
  older saves.
- Every damage amount, rate, duration, cooldown and rounding step stays as it
  is: a hit that takes whole points today takes the same whole points.
- Non-goals: any change to how a creature is hurt or healed, the witch's code,
  species health values, boss tuning, new resistances.

## Acceptance

- [ ] The same seeded scenarios give the same death ticks, kill order, loot and
      gold as before, and one and several workers give equal digests.
- [ ] Existing creature tests pass with only their health and armor readings
      converted; no expected death, kill or drop changes.
- [ ] Only stored digests and fingerprints that contain health or armor move;
      each is listed with the reason.
- [ ] A save made while a creature is part-way damaged loads and continues
      identically.
- [ ] A test shows that a creature one thousandth above zero is alive and reads
      as 1 health point.
- [ ] No showcase scenario (pure refactor); `## Result` says so.

## Result

Written at delivery.
