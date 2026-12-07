---
id: gold-pickups
title: Gold pickups and run economy
status: planning
priority: 26
track: gameplay
depends: [explosions-debris]
areas: [sim-rules, entities, ui, persistence-core]
---

## Why
No gold exists in the world. Noita's descent pillar requires gold as currency for sanctuary shop (wands, spells, perks, healing). Gold drops from destroyed gold veins, enemies, and debris. Player collects by proximity. Gold persists across levels in a run. This enables the shop/wand-editing loop between biomes.

## Scope
- `Gold` material (already exists as material ID) spawns in world gen: gold veins in caves, rare gold nuggets in treasure rooms
- Gold debris from explosions-debris (destroyed gold veins → gold nugget debris)
- Creature death drops gold (amount per species in biome roster)
- Player gold counter in `CaveRun` session state, persisted in save
- Collection: player picks up gold debris/nuggets within 2-cell radius automatically
- HUD shows gold count (extends existing HUD)
- Gold spent in sanctuary (future goal: sanctuary-gameplay-space)
- Save codec: gold count in run save
- Deterministic: gold spawn locations and amounts fixed by seed

## Acceptance
- New run: gold veins visible in cave walls (distinct color)
- Mine gold vein with digging spell → gold nugget debris spawns, player collects → HUD gold increases
- Kill creature (when health-damage-system lands) → gold drops, player collects
- Gold persists across level transition (restart level → gold retained; new run → gold reset)
- Save → quit → load → gold count restored
- World map POI shows gold vein locations (integrates with world-map-discovery)
- Performance: gold tracking negligible (< 0.1 ms/tick)