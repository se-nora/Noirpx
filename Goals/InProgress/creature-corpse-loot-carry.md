---
id: creature-corpse-loot-carry
title: Corpses, loot tables, and carried wands
status: inprogress
priority: 42
complexity: 8
runner: claude
track: noita
depends: [creature-species-framework, creature-attack-archetypes, gold-pickups, wand-stats, flasks]
blocked-by: []
areas: [entities]
---

## Why
Noirpx creatures vanish into blood and five gold cells. Noita leaves physical corpses, varied loot, and humanoid enemies that carry and use wands and flasks, which ties combat to the material and wand systems.

## Scope
Add a corpse entity or cell footprint that settles, can burn or be destroyed, and emits species-specific blood/gibs. Add per-species loot tables for gold, flasks, and wands. Humanoid species carry a wand or flask, use it through the existing attack path, and drop it on death for the player to pick up. Keep drops deterministic and capped.

## Acceptance
- Corpses settle on terrain, burn, and leave a visible remains footprint; blood/gib output is species-specific. - Loot tables produce deterministic gold, flask, or wand drops and never duplicate a carried item. - A wand-carrying creature casts through its carried wand and drops it on death; the player can pick it up. - Same seed and inputs replay identically; drop counts respect caps.
