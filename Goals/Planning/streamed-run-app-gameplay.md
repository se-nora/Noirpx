---
id: streamed-run-app-gameplay
title: Streamed run gameplay in the app — health, creatures, hazards, save, and HUD
status: planning
priority: 30
track: noita
depends: [world-streaming-host-integration, world-streaming-run-vitals, world-streaming-creatures, world-streaming-host-priority-residency, run-save-resume]
blocked-by: []
areas: [app-host, ui, sim-rules, worldgen, streaming]
---

## Why

PLAN.md current state (v0.69.0): "StreamedRun is wired into the app behind the launch argument `-noirpx.settings.debug.streamedRun`... with no title entry, health, creatures, hazards, save or world map. Closing the gap in play also requires a continuous run (`world-continuous-descent`), navigation aids, vitals, and content per biome." The `world-streaming-host-integration` goal (merged 0.224.0) wired the streamed world into the app but PLAN.md explicitly notes "app-side behaviour not yet verified by execution." This goal closes the gameplay gap: make the streamed run a fully playable mode in the app with vitals, creatures, save/load, and HUD.

## Scope

**Streamed run session (SimulationCore/Session):**
- `StreamedRun` adds:
  - Health/damage integration via `world-streaming-run-vitals` (player HP, fall damage, material contact damage, status effects)
  - Creature spawning and AI via `world-streaming-creatures` (biome rosters from `biome-creature-rosters`, nests from `creature-spawner-nests-*`)
  - Hazards from `world-biome-hazards` (lava, acid, gas, steam, biome-specific)
  - Save/load via `run-save-resume` (codec v4, run state, world state, session state)
  - Level transition via `world-continuous-descent` (biome bands, sanctuary every N bands)

**Host/UI (AppleHost/GamePresentation):**
- Title entry button for Streamed Run (from `world-streaming-title-entry`)
- In-game HUD: health bar, gold, depth, map, vitals (from `world-streaming-run-hud-map`, `world-streaming-run-vitals`)
- Priority-driven residency rendering (from `world-streaming-host-priority-residency`): visible chunks rendered, missing chunks dark magenta
- Camera clamp for 509-cell view (existing `FixtureViewport` logic)
- Save & Quit in sanctuary / on death

**Integration:**
- `GameModel` / `RunRequestGate` selects Streamed Run mode
- `StreamedRun` replaces `CaveRun` when title button pressed
- Streaming window follows camera center (clamped focus per `world-streaming-host-integration` decisions)
- Modified chunk persistence (`world-streaming-modified-chunk-persistence`) for save/load

**Tests:**
- Host test: Streamed Run launches from title, player takes damage, health depletes, death summary shows
- Host test: Save & Quit in sanctuary restores to same state
- Host test: Camera follows descent, chunks stream in, no visible missing chunks at priority residency
- Sandbox scenario `StreamedRunDescent` — scripted descent through 2 biome bands, 1 sanctuary, 500 ticks, renders to MP4

## Acceptance

- Streamed Run selectable from title screen (no launch argument required)
- Player has health bar; contact with lava/acid/fire damages; fall damage works; death shows run summary
- Creatures spawn per biome roster, move, attack, die; gold drops collected
- Biome transitions visible; sanctuary appears every 2 bands with heal/shop/perks
- Save & Quit works; load restores exact state (deterministic replay)
- Priority residency: no dark magenta "missing chunk" fill within visible viewport at steady descent
- Sandbox scenario renders MP4 showing full descent, combat, sanctuary, save/load
- `swift test --parallel -c release` passes

## Result

Written at delivery.
