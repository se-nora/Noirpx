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

## Result

The player now has the same status slots as creatures (`CaveRun.playerStatuses`), empty on every new run, with one public entry `applyPlayerStatus` that uses the creature refresh rule (re-applying keeps the larger duration and potency). `CaveRun.advance` ticks them once per tick. Burning and poisoned deal `potency * 1000 / 60` thousandths of a hit point per tick (potency is HP per second for the player) through `damagePlayer` and never refresh themselves. Burning deaths record `.fire`, poison deaths the new `.poison` cause; fire immunity blocks burning damage only. No ticking after death, while level completion is latched, or in the sanctuary; statuses clear on sanctuary entry and on the next level; a same-tick death beats level completion. `sessionDigest` covers the slots when any is active.

Effect on players: run saves are now version 7; version 6 saved runs no longer load. `rulesVersion` stays 22, and `docs/interfaces/save-format.md` now lets a new `DamageCause` code ship with a format version bump.

Also changed: the player audio flush reads `simulation.currentTick` instead of building a snapshot (same value, one allocation source fewer per damage tick).

Showcase scenario: none, because nothing in the game applies a player status yet; `player-status-hazard-mapping` should add the first one.

Verification: code review APPROVE; PlayerStatus tests 29/29; `scripts/checks.sh --quick` exit 0 (2547 passed, 40 skipped); macOS Debug build succeeded and a headless capture shows the title screen.

Unverified: the muted launch of the app window has no artifact, and that instance could not be closed by the pass (`kill` denied). Linker and tool warnings of the app builds are covered only by the delivery checks. No iPhone or performance measurement beyond the allocation tests. How statuses feel in play is unobserved until hazards apply them.
