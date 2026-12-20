---
id: creature-ranged-infighting
title: Ranged and non-melee creatures target hostile creatures
status: planning
priority: 41
complexity: 6
track: noita
depends: [creature-factions-and-packs]
blocked-by: []
areas: [entities]
runner: claude
---

## Why
Only melee creatures fight other factions today. Shooters, bombers and other non-melee attack modes still aim only at the player, so mixed-faction fights are one-sided.

## Scope
Let non-melee attack modes (shooters, suicide bombers, healers where relevant) select hostile creature targets through the existing target selection, aim projectiles and blasts at them, and respect the friendly-fire gate. Reuse the explosion owner and projectile ownership already carried by the faction slice. Out of scope: morale, new species, streamed pack grouping.

## Acceptance
- A shooter of one faction fires at a hostile creature in range and damages it; the same shooter does not damage a same-faction creature while friendly fire is off.
- A suicide bomber's blast hurts hostile creatures and spares allies unless friendly fire is on.
- Behavior is deterministic per seed; the save and digest layout changes only where a new field is needed, with docs updated.
- A showcase scenario shows a ranged exchange between two factions within its time box.
