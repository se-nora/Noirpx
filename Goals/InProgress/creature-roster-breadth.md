---
id: creature-roster-breadth
title: Reach a varied bestiary across every biome
status: inprogress
priority: 46
complexity: 7
track: noita
depends: [creature-species-framework, creature-mobility-archetypes, creature-attack-archetypes, creature-defenses-and-status, creature-factions-and-packs, creature-spawn-ecology, creature-visual-identity, creature-corpse-loot-carry, creature-segmented-worms, creature-boss-encounters]
blocked-by: []
areas: [entities, docs-interfaces]
runner: claude
---

## Why
The individual mechanics only pay off if the roster is broad enough that each biome reads differently. This goal sets and verifies the actual breadth target so the work does not stop at three reskinned walkers.

## Scope
Fill the roster to at least eighteen original species spanning the movement, attack, defense, faction, and loot axes. Tune per-biome weights so every biome spawns at least four species with distinct silhouettes, and document the roster and coverage matrix in `docs/interfaces/creatures.md`. This goal adds species definitions and tuning, not new mechanics; missing mechanics belong to their own goal.

## Acceptance
- At least eighteen species exist, each with a unique combination of movement, attack, defense, faction, size, and loot profile. - Every biome spawns at least four species, and no two biomes share the same species set. - `docs/interfaces/creatures.md` lists every species, its stats, spawn tags, and the coverage matrix. - A fixed-seed capture gallery shows every species, and deterministic replays pass for each biome. - No species shares a name, silhouette, and palette with another; all names and art are original.
