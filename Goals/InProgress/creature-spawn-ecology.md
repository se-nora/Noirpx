---
id: creature-spawn-ecology
title: Biome and depth spawn tables with packs and budgets
status: inprogress
priority: 40
track: noita
depends: [creature-species-framework, cave-vertical-biome-layers, biome-descent]
blocked-by: []
areas: [worldgen]
---

## Why
Cave Run always spawns 3–5 crawlers regardless of depth or biome. Noita's danger comes from different ecologies per layer, with packs, rare species, and density that rises as you descend.

## Scope
Replace `generateCreatureSpawns` with weighted per-biome and per-depth spawn tables driven by species spawn tags. Support size tiers, group/pack sizes, rare species, a per-level population budget that scales with depth, and hard exclusions for the spawn pad, sanctuary, and descent corridor. Spawns stay deterministic from seed and level index.

## Acceptance
- Each biome has a distinct species distribution; the same seed and level index produce identical spawns and the same digest inputs. - Population count scales with depth within the budget; surface, mid, and deep levels differ in species mix and group size. - No spawn occurs inside the spawn-pad safety radius, sanctuary, or descent corridor. - Tests cover ten seeds per biome for valid floors, uniqueness, and budget. - Spawn generation stays within the level-generation performance budget.
