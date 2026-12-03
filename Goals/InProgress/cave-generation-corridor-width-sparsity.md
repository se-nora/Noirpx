---
id: cave-generation-corridor-width-sparsity
title: Fix cave generation — replace corridor-heavy layout with Noita-like natural caverns, sparse corridors
status: inprogress
priority: 15
track: worldgen
depends: []
blocked-by: []
areas: [worldgen]
---

## Why

Current cave generation produces a **corridor-heavy** layout that feels nothing like Noita:

1. **Corridors too narrow**: `BranchGenerator` carves 3-wide corridors (`for dx in -1...1`), but `FixtureCharacter` is **5 wide × 9 tall**. The player cannot fit, let alone jump (needs headroom). Even widened to 5-7, corridors are the wrong primitive.

2. **Wrong primitive**: Noita's world is **natural caves/caverns** (irregular, organic shapes from cellular automata / noise) with **sparse corridors** connecting them. Our generator makes corridors the *primary* structure and rooms the exception — inverted.

3. **Branch count still low**: 1-3 branches (or even 4-7) per 1024×512 level is sparse. Noita feels dense because the *entire space* is explorable cave, not a spine with rare side branches.

**Noita reference (from 80.lv / community analysis):**
- World generated via cellular automata / noise → large irregular caverns
- Corridors are rare, short connectors between caverns (often dug by player)
- Vertical shafts exist but are wide (8-12 cells) and part of the cavern network
- Player (≈8-12px) fits comfortably with jump headroom in all natural spaces

## Scope

**Architectural shift:** Move from "corridors + rooms" to "caverns + rare connectors".

**Files to modify:**
- `Sources/SimulationCore/World/CaveWorldGenerator.swift` — **primary**: replace shaft+branch architecture with cavern generation
- `Sources/SimulationCore/World/BranchGenerator.swift` — **deprecate/remove** or repurpose as "connector generator"
- `Sources/SimulationCore/World/CaveWorldSize.swift` — may need new size tiers

**Algorithm sketch (cavern-first):**
1. **Base noise**: Generate 2-3 layers of simplex/perlin noise at different scales (large caverns, medium chambers, detail)
2. **Threshold + cellular automata**: Convert to solid/empty, run 1-2 CA smoothing passes for organic walls
3. **Ensure connectivity**: Flood-fill from spawn; carve shortest-path corridors (5-7 wide) only where needed to connect disjoint regions
4. **Vertical shafts**: Carve 1-2 wide main descent paths (9-12 wide) through the cavern network — these *are* caverns, not separate structures
5. **Reward pockets**: Place sealed pockets / vaults as rare dense-material clusters within caverns, not at corridor ends
6. **Biome bands**: Apply material paints (gold, magic liquid, etc.) as density-modulated noise layers within caverns

**Character fit constraints (non-negotiable):**
- Minimum horizontal clearance: **7 cells** (5 body + 1 each side for comfort)
- Minimum vertical clearance in traversable paths: **11 cells** (9 body + 2 jump headroom)
- All cavern interiors and connectors must meet these

## Acceptance

- **No corridor maze:** Visual inspection — world looks like interconnected caverns, not a corridor network
- **Character fits everywhere:** Player can walk/jump through 95%+ of empty space without digging
- **Density:** At 1024×512, >60% of world area is explorable cavern (vs. ~10% currently)
- **Vertical flow:** Descent feels like dropping through caverns with occasional tight spots, not a single shaft
- **Deterministic:** Same seed → identical layout; no new RNG

## Verification

Manual:
1. Launch game, start new run
2. Observe world map / debug render — should see organic caverns, not grid corridors
3. Play 5+ minutes — should rarely need to dig to progress (only for sealed rewards)
4. Jump in caverns — headroom sufficient

Automated:
- Add test: `testCavernClearanceMeetsCharacter` — flood-fill from spawn, verify 95%+ reachable cells have ≥7 horizontal / ≥11 vertical clearance in local neighborhood
- Add test: `testCavernAreaRatio` — empty area / total area > 0.6
- Keep `CaveWorldGenTests` passing (update expectations)
