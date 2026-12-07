---
id: audio-ambient-beds
title: Biome ambient bed loops with crossfade on transition
status: planning
priority: 20
track: noita
depends: [audio-assets-music-layers, world-biome-registry]
blocked-by: []
areas: [audio, worldgen]
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation) lists "audio engine landed (0.74.0); assets/spatial/ambient/settings pending". The `audio-assets-music-layers` goal (p20, waiting) produces 16 music stem .caf files (base + layer1 × 8 biomes) for the music system. This goal implements the ambient bed playback: a continuous, looping ambient track per biome that crossfades smoothly when the player transitions between biomes. Uses the dual-layer stems from `audio-assets-music-layers` (base + layer) and biome data from `world-biome-registry`.

## Scope

**Audio (SimulationCore/AppleHost):**
- `AmbientBedPlayer` — manages dual-layer ambient playback per biome
  - Loads base + layer stems for current biome from `audio-assets-music-layers` manifest
  - Plays both layers looped; layer volume modulated by depth/intensity (0.0–1.0)
  - On biome change: crossfades old→new over 3 seconds (configurable)
  - Uses `AudioEvent.ambientBed(biome:, tick:)` from simulation to trigger changes
  - Respects `audio-spatial` listener position for subtle stereo spread (not full 3D)

**Integration:**
- `GameModel` / `AudioEngine` hosts `AmbientBedPlayer`
- `world-biome-registry` provides biome→ambient stem mapping
- `world-continuous-descent` and `world-streaming-host-integration` trigger biome change events
- `audio-mixer-5bus-stealing` (p26, split) provides music bus for ambient

**Tests:**
- Unit test: crossfade completes in 3s, no gap, no overlap artifacts
- Unit test: biome change mid-crossfade handles correctly (new target)
- Sandbox scenario `AmbientBedTransition` — scripted descent through 3 biomes, verifies crossfade timing

## Acceptance

- Each of 8 biomes has a distinct ambient bed (base + layer) playing continuously
- Crossfade on biome transition: 3s, smooth, no audible gap or click
- Layer volume responds to depth/intensity parameter (0.0 = base only, 1.0 = full mix)
- Deterministic: same biome sequence → identical audio timeline
- Sandbox scenario renders audio track (via headless capture) for verification
- `swift test --parallel -c release` passes; `xcodebuild` macOS Debug builds

## Result

Written at delivery.