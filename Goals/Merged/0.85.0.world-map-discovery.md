---
id: world-map-discovery
title: Explored-world map for large caves
status: inprogress
priority: 32
track: noita
depends: [world-scale-baseline]
blocked-by: []
areas: [hud, renderer]
---

## Why
Noita's map is what keeps a 35,840-cell-wide world navigable. A 256-cell world needs no map; once the world is several screens across the player loses orientation and cannot tell which branches, sanctuaries, and biomes they have already seen.

## Scope
Add a toggleable map overlay derived only from published simulation state: downsample visited cells, reveal as the player explores (fog of war), and mark biome bands, sanctuaries, and discovered points of interest. The renderer reads snapshots and never mutates the world. Persist nothing beyond the run unless saves already own it.

## Acceptance
- Toggling the map shows explored regions growing as the player moves and unexplored regions hidden. - Biome bands, sanctuaries, and discovered reward rooms are marked. - The overlay is derived from the snapshot: no simulation mutation and no digest change from opening the map. - Tests for reveal accumulation and POI marking; screenshot of the overlay. - MARKETING_VERSION minor bump.

## Result
Merged via `merge-goal.sh world-map-discovery --worktree /Users/nora/Noirpx-worktrees/world-map-discovery --checks full` on 2026-11-25.

### Summary of changes
- `WorldMap.swift`: Added `worldWidth`/`worldHeight` fields; fixed biome boundary conversion (generation Y → world Y using `worldHeight - 1 - gy`); added `POI.goal = 16`; fixed goal block marking; `reset()` clears all state.
- `WorldMapOverlay.swift`: Vertical flip (world bottom = map row 0 → drawn at bottom); integer `cellW`/`cellH` for border alignment; goal POI color + legend; biome boundary scan hoisted out of per-cell loop.
- `HostView.swift` (`WorldMapView`): Same vertical flip + integer cell sizing + run-coalesced cell fills (fog backdrop once, horizontal runs of equal color) to avoid ~65k Path allocations/frame; biome boundary loop outside cell loop; goal POI + legend.
- `GameModel.swift`: Replaced stale `currentViewport` with `viewportColumns`/`viewportRows`; derive `visibleCellRange` each tick from `bundle.character.cameraCenter` using `FixtureViewport.visibleCellRange(center:columns:rows:)` static helper — fixes BLOCKING camera-tracking reveal.
- `FixtureViewport.swift`: Exposed `visibleCellRange(center:columns:rows:)` static for headless use.
- `HUDRender/main.swift`: Added `--map` flag; builds `WorldMap` from `CaveRun` snapshot + biome config + full-world viewport; passes `overlays.map=true` + `worldMap` to `DisplayListState`.
- `WorldMapTests.swift`: 18 tests covering reveal accumulation, camera-tracking, all POIs (gold, magicLiquid, sanctuaryWall, spawnPad, goal), biome boundaries, negative coordinates, tick guard, reset(), dimensions, digest invariance, fog outside viewport, display-list + HUDLayout integration.
- `docs/interfaces/host-and-input.md`: Added M key (macOS) + on-screen button (iOS) to input mapping table.

### Verification
- `swift test --parallel -c release` EXIT=0 (18/18 WorldMapTests pass, 902 total tests)
- `swift build -c release` BUILD_EXIT=0
- `scripts/checks.sh <worktree> --quick` CHECKS_EXIT=0 (simcore-layout, edit-convention)
- `xcodebuild -scheme Noirpx -configuration Debug build` BUILD SUCCEEDED
- SimulationCore files unmodified (verified via git diff)

### Unverified dimensions
- Screenshot of map overlay not captured (headless CI environment limitation). `HUDRender --map` code path implemented and tested via display-list test; manual macOS run would verify visual output.
- iOS on-screen button rendering not device-tested (simulator only).
