---
id: player-status-effect-slots
title: Player status slots and tick pipeline
status: inprogress
priority: 25
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [sim-rules, character]
runner: claude
group: player-status-effects
---

## Why

The player has health in thousandths of a hit point (`CaveRun.healthThousandths`) and no `StatusSlots`. The creature status system (`StatusSlots`, `StatusEffect`, `StatusTickResult`) already exists and is reusable. Player status effects cannot be implemented until the player has a parallel slot structure and a per-tick tickdown/expiry pipeline in `CaveRun.advance`. This is the smallest coherent first slice — everything else (hazard mapping, visual flags, replay) builds on it.

## Scope

- Add `statuses: StatusSlots` field to `FixtureCharacter` (or equivalent player state in `CaveRun`), initialized empty
- Add per-tick player status tickdown in `CaveRun.advance`: decrement durations, expire at zero, return periodic damage by type
- Add player periodic damage application (burning → `.fire`, poisoned → `.poison`) through a status-aware damage path that does NOT re-apply status side effects (prevents burning from refreshing itself)
- Persist player statuses through save/encode/decode and include in `sessionDigest`
- Player statuses do not block movement/attack in this slice (frozen/stun blocking is the visual-flags slice)

Out of scope:
- Hazard→status mapping (fire touching player → burning) — separate goal
- Visual state flags for renderer — separate goal
- Spread to adjacent flammable cells, shatter on hit — follow-up goals
- Resistance/multipliers for player damage — covered by `health-damage-system`

## Acceptance

- [ ] `FixtureCharacter` (or `CaveRun` player state) carries `StatusSlots` initialized empty
- [ ] `CaveRun.advance` ticks player statuses each tick: durations decrement, expire at zero, no heap allocation
- [ ] Burning status applies periodic fire damage each tick; poisoned applies periodic poison damage
- [ ] Periodic damage does not re-apply status side effects (durations remain authoritative, burning cannot self-refresh)
- [ ] Player statuses are included in `sessionDigest` so identical exposure = identical digest
- [ ] Save/load preserves player status state across encode/decode
