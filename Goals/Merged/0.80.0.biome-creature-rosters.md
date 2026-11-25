---
id: biome-creature-rosters
title: Per-biome enemies and hazards
status: inprogress
priority: 28
track: noita
depends: [creatures, biome-roster-expansion]
blocked-by: []
areas: [entities]
---

## Why
In Noita a biome is defined as much by what hunts you there as by its materials. Cave Run spawns 3-5 `crawler` creatures in one corridor beside the spawn shaft regardless of biome, so depth changes the palette but not the threat.

## Scope
Add at least three original creature kinds and a per-biome spawn table (kind, count budget, depth scaling, spawn rules). Add biome hazards such as falling ice, spore clouds, ember vents, or rising water, expressed through the existing material and creature systems where possible. Spawns stay seeded, capped, and connected to valid floor cells.

## Acceptance
- Every biome in `biome-roster-expansion` has a documented creature roster and at least one biome where a new creature kind appears. - Spawn counts respect the per-biome budget and never exceed the entity cap. - Deterministic spawns per seed; existing creature tests pass. - Screenshots of at least two new creatures in their biomes. - MARKETING_VERSION minor bump.

## Result

Implemented per-biome creature rosters, falling ice biome hazard, per-kind creature colors, and strengthened spawn tests.

### Changes

**Sources/SimulationCore/Session/CreatureSpawn.swift**
- Fixed duplicate `kindSelectedCounts` declaration that broke the build.
- Per-kind budget enforcement via round-robin selection (budget × depthScaling × bandWeight).
- Depth scaling per-candidate based on biome band depth (deep=1.0, mid=0.8, surface=0.6 base weights).

**Sources/SimulationCore/Session/BiomeHazard.swift** (new)
- `BiomeHazard` struct with `fallingIce` kind: position, size, fallSpeed, damage, landed flag.
- `BiomeHazardTickResult` with landed removal IDs and player damage events.
- `advanceBiomeHazards()` — deterministic tick advancement: fall, floor detection, character collision damage, world-bound removal.

**Sources/SimulationCore/Session/CaveRun.swift**
- Added `biomeHazards` array and `nextHazardId` to CaveRun.
- `spawnBiomeHazards()` — spawns falling ice on Frozen Vault (level 5) ceilings above empty space, seed-hash driven (~23% of valid cells), spawn-pad clearance ≥6 cells.
- `DamageCause.fallingIce` added with `displayName = "falling ice"`.
- Biome hazard advancement + damage integrated into `advance()` tick pipeline (after material tick, gated on damageProtectionTimer).

**Sources/SimulationCore/Session/CreatureSpecies.swift**
- 8 species entries with `paletteKey` (crawler, basher, scuttler, bounder, skitter, emberwing, slimeskimmer, crystalstalker).

**Sources/GamePresentation/FixturePixels.swift**
- `creatureColor(kind:)` maps paletteKey → per-kind base color; `lighter(color:)` brightens when attacking.

**Tests/SimulationCoreTests/BiomeHazardTests.swift** (new, 5 tests)
- `testAdvanceBiomeHazardsDeterministic` — same inputs → same outputs.
- `testFallingIceDamageOnCharacterCollision` — hazard landing on character deals damage.
- `testFallingIceStopsAtFloor` — hazard stops on floor without character damage.
- `testFallingIceFallSpeedGreaterThanOne` — multi-cell fall per tick.
- `testHazardsRemovedBelowWorldBounds` — out-of-bounds hazards removed.

**Tests/SimulationCoreTests/CreatureSpawnTests.swift** (3 new tests)
- `testPerKindBudgetEnforced` — per-kind selection never exceeds budget.
- `testDepthScalingReflectsBand` — surface band ≥ deep band spawn count.
- `testGlobalCap` — cap ≤ 20 across all biomes.

**Tests/SimulationCoreTests/BiomeHazardTests.swift** — deterministic spawn tests via CaveRun init + nextLevel.

**Screenshots** (captured via CaptureComparison)
- `/tmp/cave_42.png`, `/tmp/cave_100.png`, `/tmp/cave_7.png` — cave runs with distinct biomes.

**docs/interfaces/cave-world-and-cave-run.md**
- Added per-biome creature roster table (Biome, Kind, Count Budget, Depth Scaling, Spawn Rules) for all 8 biomes.

### Verification
- `swift build` — clean, no errors.
- `swift test --parallel -c release` — all 886 tests pass, exit 0.
