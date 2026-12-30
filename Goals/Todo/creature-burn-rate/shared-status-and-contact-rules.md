---
id: shared-status-and-contact-rules
title: Burning, poison, ice and hazard contact hurt creatures and the witch by one rule
status: todo
priority: 22
complexity: 7
epic: creatures
depends: [creature-health-thousandths, player-harm-step]
blocked-by: []
areas: [sim-rules, entities, streaming, persistence-core, sandbox-scenarios]
group: creature-burn-rate
runner: claude
---

## Why

Project owner (2026-12-30): "the damage system should be consistent for
everything alive, creatures may have immunities too or modifiers that give them
resistances, creatures may not have unfair disadvantages".

A burning or poisoned creature loses 1 health a tick (60 a second); the burning
witch loses 5 a second and the poisoned one 3. Ordinary creatures have 2 to 8
health, so they die in under a fifth of a second and fire rarely travels with
them. Frozen lasts 180 ticks on a creature and 120 on the witch. The witch's
numbers are the reference. This serves PLAN.md's reactive terrain and hostile
caves pillars.

## Scope

- One definition of harm, in the module `player-harm-step` creates, used by
  creatures and the witch in Cave Run and the streamed world. A status's
  `potency` means health points per second for every body.

| Harm | Value for every body |
|---|---|
| Burning | 5 health a second for 180 ticks |
| Poison | 3 health a second for 240 ticks |
| Frozen | 120 ticks |
| Blast stun | 60 ticks |

- Material contact is one rule: a hazard needs at least 2 body cells; lava and
  acid damage counts per cell and fire is flat, with the witch's current rates;
  acid poisons; fire removes frozen; ice touching a wet body freezes it.
- A body's differences come only from its resistance profile, armor, size,
  health, and for the witch her perks. Immunities stay: a fire-immune species
  takes nothing from burning or fire.
- Code: `StatusSlots.swift`, `StatusTickResult.swift`, `Creature.swift`
  (`advance`, `applyDamage`, `applyPeriodicDamage`, `tickStatuses`,
  `MaterialDamage`), `CreatureSpecies.swift`, `CaveRun.swift`. Periodic damage
  goes through `applyDamage`, applied in a fixed order (fire, then poison),
  never by dictionary order.
- The creature-only cooldowns (`damageCooldown`, `materialDamageCooldown`) are
  deleted. Bump `SaveCodec.runFormatVersion`, `digestVersion` and
  `rulesVersion`. No migration.
- Showcase: the witch, a crawler, a worm and an emberwing in the same fire, in
  `Sources/SandboxScenarios/Scenarios/` with its `SandboxCatalog.all` line.
- Update `docs/interfaces/creatures.md` and
  `docs/interfaces/cave-world-and-cave-run.md`.
- Non-goals: blasts, shots, falling, water against fire
  (`wet-fire-interaction`), species health, new resistances, the witch's rates.

## Acceptance

- [ ] A test puts a creature with the neutral profile and the witch on the same
      cells: both lose the same thousandths on every tick, for fire, lava, acid
      and ice.
- [ ] One ignition costs 14.94 health: a 20-health worm survives it, a
      3-health crawler dies on the 37th burning tick, an emberwing loses
      nothing.
- [ ] Acid poisons a crawler and not a species immune to poison.
- [ ] A wet creature on ice freezes for 120 ticks, as the witch does.
- [ ] The witch's damage from statuses and hazards is unchanged; her existing
      tests pass unmodified.
- [ ] Same-seed runs give equal digests on one and on several workers, and a
      save made while a creature burns continues identically.
- [ ] The showcase shows the four bodies burning at the same rate within its
      time box, with the immune one unhurt; a test asserts it and the MP4 path
      is in the QA evidence.
- [ ] Moved pins and fingerprints are listed with the reason.

## Result

Written at delivery.
