---
id: player-status-visual-flags
title: Player status visual state flags for renderer
status: inprogress
priority: 26
complexity: 3
track: noita
depends: [player-status-effect-slots]
blocked-by: []
areas: [sim-rules, character]
group: player-status-effects
---

## Why

The renderer (MetalRenderer via DisplayListState) needs to know when the player is burning/poisoned/frozen/stunned to provide visual feedback. Currently `DisplayListState` has no player status fields. The status slots exist after `player-status-effect-slots`; this slice exposes them as presentation-only flags so the HUD/renderer can react without mutating simulation state.

## Scope

- Add player status flags to `DisplayListState` (e.g., `playerBurning`, `playerPoisoned`, `playerFrozen`, `playerStunned` as `Bool`)
- Populate flags from `CaveRun` player `StatusSlots` each tick (read-only consumption of simulation state)
- No Metal shader changes, no particle effects, no HUD art in this slice
- Flags are presentation-only: rendering never mutates `FixtureCharacter` or `CaveRun`

Out of scope:
- Metal shader color changes for burning/frozen
- HUD status icons or bars
- Particle effects on status application

## Acceptance

- [ ] `DisplayListState` carries four player status boolean flags
- [ ] Flags are set from `CaveRun` player statuses each tick (reading only, no mutation)
- [ ] A headless HUD test can read player status flags from `DisplayListState`
- [ ] Flags clear when status expires (duration reaches 0)
