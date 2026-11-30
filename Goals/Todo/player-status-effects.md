---
id: player-status-effects
title: Player status effects
status: todo
priority: 38
track: noita
depends: [player-status-effect-slots, player-status-hazard-mapping, player-status-visual-flags, player-status-replay-test]
blocked-by: []
areas: [sim-rules, character]
group: ""
---

## Why

Fire, acid, lava, poison gas exist but player only takes raw HP. Status effects (burning, poisoned, frozen, stunned) make material interactions *feel* distinct and create the "everything is dangerous" loop from PLAN.md pillar 5. This parent goal coordinates four independent sub-goals that together deliver the core status pipeline for the player.

## Scope

This parent goal is complete when all four sub-goals merge:
1. `player-status-effect-slots` — `StatusSlots` on player + per-tick pipeline in `CaveRun.advance`
2. `player-status-hazard-mapping` — Fire→burning, acid→poisoned, ice→frozen, explosion→stunned
3. `player-status-visual-flags` — `DisplayListState` flags for renderer/HUD
4. `player-status-replay-test` — Deterministic replay test covering player statuses

Out of scope:
- Spread to adjacent flammable cells (follow-up goal)
- Shatter on hit while frozen (follow-up goal)
- Wet status from water contact (follow-up goal)
- Resistance/multipliers for player damage (covered by `health-damage-system`)

## Acceptance

- [ ] All four sub-goals merged and passing checks
- [ ] Fire contact → burning (3s, 5 DPS), acid → poisoned (4s, 3 DPS), ice (wet) → frozen (2s, slow), explosion → stunned (1s, input lock)
- [ ] Visual flags available in `DisplayListState` for renderer
- [ ] Identical exposure sequence = identical effect timeline (replay test)