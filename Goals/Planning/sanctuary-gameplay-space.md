---
id: sanctuary-gameplay-space
title: Sanctuary safe zone with heal, shop, wand editing, and perks between levels
status: planning
priority: 22
track: noita
depends: [world-continuous-descent, sanctuary-run-save, wand-sanctuary-assemble-ui, perk-expansion]
blocked-by: []
areas: [app-host, ui, sim-rules, worldgen]
---

## Why

PLAN.md pillar 4 (descent and run structure) lists "safe zone and shop (`sanctuary`)", "perks (`perks`)", and "gold (`gold-pickups`)" as missing. The `sanctuary-run-save` goal (p40, planning) only addresses saving while in the sanctuary. `wand-sanctuary-assemble-ui` (p38, waiting) addresses wand assembly UI. `perk-expansion` (p35, ready) defines perk data. `gold-pickups` was merged (0.48.0) but not integrated into a shop. No goal implements the sanctuary as an actual gameplay space: a safe zone between biome levels where the player heals, spends gold at a shop, edits wands, and chooses a perk before descending further.

## Scope

**World generation (SimulationCore/World):**
- `SanctuaryGenerator` — generates a sanctuary chunk at biome boundaries (every N levels, configurable)
  - Flat floor, sanctuary walls (indestructible), heal pedestal, shop keeper entity, perk altar
  - Size: ~64×64 cells, centered on descent shaft

**Simulation (SimulationCore/Session):**
- `SanctuarySession` or `CaveRun` sanctuary mode — pauses normal simulation hazards
  - Heal pedestal: restores health to max, clears burning/status over 3 seconds
  - Shop keeper: offers 3–5 items (wands, spells, flasks, perks) for gold; deterministic inventory per seed + level
  - Perk altar: presents 3 perk choices (from `perk-expansion`); picking one applies permanently
  - Wand editing: enables `wand-sanctuary-assemble-ui` panel
  - Gold spending: deducts from player gold (from `gold-pickups`)

**Host/UI (AppleHost/GamePresentation):**
- Sanctuary HUD overlay: shows gold, heal progress, shop/perk/wand panels
- Camera locks to sanctuary bounds; no descent until player chooses "Continue"
- Save & Quit enabled (via `sanctuary-run-save`)

**Integration:**
- `world-continuous-descent` places sanctuary between biome bands
- `creature-spawner-nests-entity` does not spawn in sanctuary
- `run-summary` (merged 0.54.0) shown on death, not in sanctuary

**Sandbox scenario:**
- `SanctuaryVisit` — scripted descent to sanctuary, heal, buy item, pick perk, continue

## Acceptance

- Descent through `world-continuous-descent` places a sanctuary every 2 biome bands (configurable)
- Entering sanctuary: hazards stop, health regenerates to full, status effects clear
- Shop offers 3–5 items priced in gold; buying deducts gold, adds to inventory/wand
- Perk altar offers 3 choices from `perk-expansion`; selection applies `Perk` to player
- Wand editing panel accessible (requires `wand-sanctuary-assemble-ui`)
- Save & Quit works in sanctuary (requires `sanctuary-run-save`)
- Leaving sanctuary resumes normal simulation, advances to next biome band
- Sandbox scenario runs 500 ticks, renders to MP4
- `swift test --parallel -c release` passes

## Result

Written at delivery.