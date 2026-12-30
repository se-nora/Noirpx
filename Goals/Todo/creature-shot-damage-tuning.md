---
id: creature-shot-damage-tuning
title: Tune creature shot damage against the player after cave play
status: todo
priority: 30
complexity: 4
epic: creatures
depends: [ranged-creatures-in-generated-caves, creature-burn-rate]
blocked-by: []
areas: [sim-rules, entities]
runner: claude
refinement-costs: 0.39
refinement-costs-general-purpose: 0.36
refinement-costs-manager: 0.03
---

## Why
The damage fields are already split: damage to creatures as victims comes from
`projectileDamage` until `spell-hit-damage` moves it onto the spell, and `shotHitPoints` is the damage a shot deals the player
(CreatureSpecies.swift:118; 7 for crawler-type and burstback, 14 for spitling, turretmoth and
basher, against 100 base health, CaveRun.swift:48). One projectile hurts the player at most once
(`playerHitProjectileIds`, CaveRun.swift:545-555) and passes through. Those values were never
tuned against real encounters, because ranged creatures do not yet spawn in generated caves.
Once they do, the values need a deliberate pass.

## Scope
- After `ranged-creatures-in-generated-caves`, record shots-to-kill from full health per ranged
  species and a play-tested judgement, in the Result.
- Set `shotHitPoints` per species from that. Assumption: no ranged species kills from full health
  in fewer than 5 shots; change the floor in this file if the owner disagrees.
- `creature-burn-rate` makes `shotHitPoints` what a shot deals to any body it hits, with the
  shot's status: the floor counts the status damage a shot's ignition or poison adds, and a
  changed value also changes what the shot does to other creatures.
- Keep stop-or-pass as pass-through unless the test pass shows it is wrong, and pin whichever
  holds with a test.
- Keep the `turretmoth-bolt-hits-player` showcase (TurretmothBoltHitsPlayer.swift) consistent
  with the values, and re-record its fingerprint if it moves.
Out of scope: creature-as-victim damage, spell damage, healing.

## Acceptance
- A test loops over every ranged species and asserts full-health shots-to-kill, status damage
  included, is at least the floor above.
- A test pins that one projectile damages the player once and still passes through.
- The Result lists the old and new `shotHitPoints` per species; changed digests are re-recorded
  with the reason stated.
