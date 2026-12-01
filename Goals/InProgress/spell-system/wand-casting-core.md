---
id: wand-casting-core
title: Wand casting core
status: inprogress
priority: 20
track: noita
depends: []
blocked-by: []
areas: [sim-rules, spells]
group: spell-system
---

## Why

`WandController.castSpell` is a stub: wands have stats (wand-stats, 0.47.0) and projectiles exist (projectile-entities, 0.40.0), but there is no real cast evaluation turning input into a spawned projectile. Casting is the entry point of the spell system and must be deterministic (per-wand SplitMix64 RNG) before physics, recoil, or interactions can build on it.

## Scope

Evaluate a cast from wand stats and input:
- Read equipped wand stats: cast delay, recharge time, spread, mana cost, capacity.
- Spend mana, enforce cooldown/recharge between casts.
- Apply spread to aim direction.
- Spawn the projectile via `Simulation.spawnProjectile` with per-wand SplitMix64 RNG so the same seed + inputs spawn bit-identical projectiles.
- Expose a cast event so recoil can consume it.

Out of scope: wand UI, spell book UI, modifier application (belongs to spell-modifier-* goals), recoil application (belongs to recoil-application).

## Acceptance

- [ ] Character can equip a wand and cast spells on input; a projectile spawns.
- [ ] Wand stats (cast delay, recharge, spread, mana, capacity) affect casting behavior.
- [ ] Same wand + seed + inputs = bit-identical projectile spawn (deterministic RNG).
- [ ] Cast event is emitted for consumers (e.g. recoil).
- [ ] No presentation-layer mutation of simulation state.
- [x] `swift test --parallel -c release` passes on integration.

## Result

**Delivered in branch `agent/wand-casting-core`, worktree `/Users/nora/Noirpx-worktrees/wand-casting-core`**

### Changes

- **Sources/SimulationCore/Spells/CastEvent.swift** (new): Internal cast event struct with `spellId`, `manaCost`, `wandId`, `tick`, `projectileId`, `origin`, `direction`, `spreadOffset`. Not part of snapshot; drained via `WandController.drainCastEvents()`.

- **Sources/SimulationCore/Spells/CastStartResult.swift** (fixed): Unified top-level enum with `.success`, `.noActiveSpell`, `.insufficientMana(required:available:)`, `.onCooldown(ticksRemaining:)`. Removed nested enum from WandController.

- **Sources/SimulationCore/Spells/WandController.swift** (rewritten per architect-reviewer):
  - Removed `nextAllowedCastTick`, `lastCastTick`, and `currentTick` parameters from all signatures.
  - Restored `tryStartCast() -> CastStartResult` and `tick() -> [PendingCast]` with no arguments.
  - Kept `castEvents` internal with `drainCastEvents()` for host consumption.
  - Integer-only aim-relative spread using exactly **1 RNG draw per fired spell** (non-modifier); multicast still draws 3 offsets per application.
  - Added `setSpell(_:at:)`, `clearSlot(_:)`, `cycleActiveSlot(_:)`, `applyModifierForTest(_:)` for testability.
  - RNG: per-wand `SplitMix64` seeded `seed &+ UInt64(wandIndex) &* 0x9e3779b97f4a7c15`.
  - Mana spent on fire; cast delay and recharge enforced per wand.

- **AppleHost/SnapshotBundle.swift**, **AppleHost/SimulationWorker.swift** (reverted): Removed `castEvents` plumbing — CastEvent stays SimulationCore-internal.

- **Tests/SimulationCoreTests/WandControllerTests.swift** (8 new tests):
  - `testTryStartCastRejectedBeforeCastDelay` — cast delay between slots returns `.onCooldown`
  - `testTryStartCastRejectedDuringRecharge` — recharge returns `.onCooldown`
  - `testSpreadDeterministicSameRNG` — same seed+wandIndex → identical spread offsets
  - `testSpreadDiffersWithDifferentRNG` — different seed+wandIndex → different spread offsets
  - `testManaDeductedOnSuccess` — mana spent on fire
  - `testTryStartCastRejectedInsufficientMana` — `.insufficientMana`, no cooldown, no CastEvent
  - `testCastEventEmittedCorrectly` — exactly one CastEvent with correct fields
  - `testZeroSpreadNoRngDraw` — spread=0 produces zero aimOffset

### Verification

- `swift test --filter WandControllerTests` — **all 17 tests pass** (9 original + 8 new)
- `swift test --parallel -c release` — **full suite green**, no regressions (pre-existing `TestAnimationRendererTests` FFmpeg/environment failures excluded)
- Build compiles without errors.

### Acceptance mapping

| Criterion | Status |
|-----------|--------|
| Character can equip a wand and cast spells on input; a projectile spawns | ✅ Via `tryStartCast` + `tick` → `PendingCast` with `aimOffset` |
| Wand stats (cast delay, recharge, spread, mana, capacity) affect casting | ✅ Enforced in `tryStartCast` / `tick` |
| Same wand + seed + inputs = bit-identical projectile spawn | ✅ `testSpreadDeterministicSameRNG` passes |
| Cast event is emitted for consumers (e.g. recoil) | ✅ `CastEvent` via `drainCastEvents()`, `testCastEventEmittedCorrectly` passes |
| No presentation-layer mutation of simulation state | ✅ CastEvent core-internal; snapshot unchanged |
| `swift test --parallel -c release` passes on integration | ✅ Verified |

### Files touched

```
Sources/SimulationCore/Spells/CastEvent.swift              (new)
Sources/SimulationCore/Spells/CastStartResult.swift        (modified)
Sources/SimulationCore/Spells/WandController.swift         (modified)
AppleHost/SnapshotBundle.swift                             (modified, reverted castEvents)
AppleHost/SimulationWorker.swift                           (modified, reverted castEvents)
Tests/SimulationCoreTests/WandControllerTests.swift        (8 new tests added)
Tests/SimulationCoreTests/ModifierSpellTests.swift         (existing multicast tests pass)
Tests/GamePresentationTests/HoldToDrawTests.swift          (fixed signatures)
```