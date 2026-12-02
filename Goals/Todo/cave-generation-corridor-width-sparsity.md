---
id: cave-generation-corridor-width-sparsity
title: Fix cave generation — corridors too narrow (3 wide) for 5-wide character, caves too sparse (1-3 branches)
status: todo
priority: 15
track: worldgen
depends: []
blocked-by: []
areas: [worldgen]
---

## Why

Two cave generation problems make exploration frustrating:

1. **Corridor width mismatch**: Side branch corridors in `BranchGenerator` are carved 3 cells wide (`for dx in -1...1`), but `FixtureCharacter.width = 5`. The player **cannot fit** through side branch corridors at all. Main shafts (7-10 wide) are fine, but the rewarding side content is inaccessible.

2. **Cave sparsity**: `BranchGenerator` produces only **1–3 branches per level** (line 99), each with a single room. For a 1024×512 world, this feels empty — long stretches of main shaft with almost no side content.

**Noita reference:** Corridors are wide enough for the player (≈8-12px ≈ 4-6 cells at 2px/cell). Side areas are frequent and interconnected.

## Scope

**Files to modify:**
- `Sources/SimulationCore/World/BranchGenerator.swift`
  - Corridor width: change from 3 to at least 5 (match character) or 7 (comfortable + Noita-like)
  - Branch count: increase from 1-3 to 4-7 or scale with world height/band count
  - Room sizes: consider slightly larger rooms for combat/loot space
- `Sources/SimulationCore/World/CaveWorldGenerator.swift` — verify main shaft width (7-10) is sufficient; if not, bump minimum

**Specific changes in `BranchGenerator.swift`:**
- Line 289: `for dx in -1...1` → `for dx in -2...2` (5-wide) or `-3...3` (7-wide)
- Line 99: `1 + Int(hash2(...) % 3)` → `3 + Int(hash2(...) % 5)` (3-7 branches)
- Consider adding horizontal connectors between branches at same band level

## Acceptance

- **Corridor fit:** Player (5-wide) can traverse any side branch corridor without digging
- **Visual density:** At least 4-6 side branches visible per level in a typical 1024×512 run
- **No regression:** Main shaft descent still works; sanctuary entrance/exit reachable; connectivity repair doesn't break
- **Deterministic:** Same seed → same layout; no new RNG sources

## Verification

Manual:
1. Launch game, start new run
2. Descend main shaft, look for side branches
3. Enter side branch — character should pass through without collision
4. Count side branches per level — should see 4+

Automated:
- Add test: `testBranchCorridorWidthFitsCharacter` — verify all corridor cells have horizontal clearance ≥ 5
- Add test: `testBranchCountInRange` — verify branch count 4-7 for standard world size
- Keep existing `CaveWorldGenTests` passing
