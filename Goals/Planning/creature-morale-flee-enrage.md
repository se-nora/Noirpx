---
id: creature-morale-flee-enrage
title: Creature morale: flee at low health, enrage on ally death
status: planning
priority: 40
complexity: 6
track: noita
depends: [creature-factions-and-packs]
blocked-by: []
areas: [entities]
runner: claude
---

## Why
Noita creatures flee when hurt and turn aggressive when packmates die. The factions slice deferred morale; creatures now carry pack ids and a provoked flag but never retreat or enrage.

## Scope
Add morale rules on top of the relation and pack state: cowardly species retreat at low health (a retreat mode in target selection and pathing), and a pack member's death enrages living mates (speed or damage bonus for a bounded time). Persist any new per-creature state in the creature save block and the digest, update docs/interfaces/save-format.md and cave-world-and-cave-run.md, and keep the default-population digest pins stable unless morale is intended to move them. Out of scope: new species, sprites, HUD, audio, ranged creatures.

## Acceptance
- A cowardly creature at or below its flee threshold moves away from its attacker and stops biting; a non-cowardly creature does not.
- A pack member's death enrages living pack mates within the alert radius for a bounded number of ticks, observable in damage or speed, and it ends.
- Morale state survives save and resume and is deterministic for a given seed; digests change only where intended and the change is recorded.
- A showcase scenario shows a retreat and an enrage within its time box.
