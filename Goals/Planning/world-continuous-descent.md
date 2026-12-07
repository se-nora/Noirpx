---
id: world-continuous-descent
title: Seamless vertical world with biome transitions and level progression
status: planning
priority: 14
track: noita
depends: [biome-descent, biome-roster-expansion, cave-side-areas, world-biome-registry, world-streaming-host-integration]
areas: [sim-engine, worldgen, streaming, app-host, ui]
---

## Why

PLAN.md pillar 4 lists "One continuous world per run" as missing. Current `CaveRun` is a single 1024×512 level with restart/new-run. `StreamedRun` (p21, done) generates a 16K×32K world but lacks biome transitions, level progression, safe zones, and run continuity. Noita's core loop is a seamless descent through distinct biomes with a sanctuary between each — this goal stitches the streamed world, biome registry, and sanctuary into one continuous run.

## Scope

- **Continuous world generator** (extends `StreamedWorldGenerator`):
  - World height: 32,768 cells = 8 biomes × 4,096 cells each (configurable)
  - Biome bands: `world-biome-registry` defines sequence (e.g., Mines → Coal Pits → Snowy Depths → Hiisi Base → Jungle → Vault → Temple → The Work)
  - Seamless transitions: `biome-transition-blending` (p24, planning) blends materials at boundaries over 64 cells
  - Side areas: `cave-side-areas` (p24, done) branches at biome-specific depths
  - Sanctuary rooms: every 4,096 cells (biome boundary), 256×128 safe zone with `sanctuaryWall` border
- **Run progression state** (in `CaveRun` / new `ContinuousRun`):
  - `currentBiomeIndex: Int` (0–7), `depthInBiome: Int` (cells descended in current biome)
  - `sanctuaryState: SanctuaryState` (.inSanctuary, .betweenBiomes, .exploring)
  - `visitedSanctuaries: Set<Int>` (biome indices cleared)
  - `runSeed: UInt64` (single seed for entire run)
- **Level transition**:
  - Player reaches sanctuary (bottom of biome) → `sanctuaryState = .inSanctuary`
  - Sanctuary UI: heal (full HP), shop (gold→wands/flasks/perks), wand editing, perk selection
  - "Descend" button → `currentBiomeIndex += 1`, `sanctuaryState = .exploring`, new biome generates
  - World state persists: modified chunks in completed biomes evicted but saved to `world-streaming-modified-chunk-persistence`
- **Camera & focus** (extends `world-streaming-host-integration`):
  - Focus follows player through biome transitions smoothly
  - Sanctuary: camera locks to sanctuary bounds, no world simulation
  - Biome transition: crossfade ambient audio (`audio-ambient-beds`), lighting palette shift
- **Save/load** (integrates `save-load-runs` p28):
  - Full run state: seed, biome index, depth, sanctuary state, player stats, inventory, modified chunks
  - Resume: regenerates world from seed, reapplies modified chunks, restores player at sanctuary or depth

## Acceptance

- New run → spawn in Biome 0 (Mines), descend 4,096 cells → sanctuary → Biome 1 (Coal Pits)
- Each biome has distinct materials, creatures (`biome-creature-rosters`), hazards
- Sanctuary: heal works, shop shows 3 wands + 2 flasks + 3 perks, wand editing enabled
- Descend → new biome generates seamlessly, old biome chunks evicted but persisted
- Save in Biome 3 sanctuary → quit → load → resume in Biome 3 sanctuary with full state
- Deterministic: same run seed → identical biome sequence, sanctuary positions, world layout
- `world-streaming-host-priority-residency` budget respected: ≤256 acting cells, ≤8 ms p95 tick
- Sandbox scenario `ContinuousDescent` — scripted descent through 3 biomes + 2 sanctuaries in 15000 ticks