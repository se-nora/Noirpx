---
id: spell-modifier-multicast
title: Multicast modifier with deterministic spread
status: inprogress
priority: 20
track: noita
depends: [spell-modifier-core-effects]
blocked-by: []
areas: [spell-system]
group: spell-modifiers
---

## Why

Multicast is core Noita feel: one cast fires several copies at once. It needs
a per-wand deterministic RNG for spread so replays stay bit-identical. This
goal introduces that RNG and the `aimOffset` plumbing on `PendingCast`, which
`divide_by` reuses.

## Scope

- Add a per-wand `SplitMix64` RNG to `WandController`, seeded from the run seed
  and wand index (not the global simulation RNG). Conform `SplitMix64` to
  `Equatable, Sendable`.
- Add `aimOffset: CellPosition` (default `(0, 0)`) to
  `WandController.PendingCast`.
- Make `applyModifier` `mutating` so it can advance the RNG.
- Implement `multicast`: return N copies (N = 3 for the first slice) of the
  carrier blueprint, each with a deterministic symmetric aim offset. Consume
  `rng.next()` only for deterministic jitter; fixed symmetric offsets when the
  RNG is unused.
- Apply `aimOffset` when the host casts the pending blueprint (offset the
  target position before `spawnProjectile`).
- Add the `multicast` recipe to `RecipeRegistry.standard` with
  `flags: [.isModifier]`.
- Unit tests for copy count, spread, and RNG determinism (same seed = same
  offsets).

Out of scope: true multi-slot multicast (consuming N following spells) —
belongs to `spell-modifier-chaining`; divide_by split; payloads.

## Acceptance

- [ ] `multicast` spawns N carriers with an observable spread vs. a single
      cast; test asserts N spawned entities with distinct aim directions.
- [ ] Same seed + wand + inputs = bit-identical spread (deterministic replay
      test).
- [ ] `multicast` recipe resolves in `RecipeRegistry` and matches after base
      recipes.
- [ ] Existing `WandControllerTests` pass; new multicast tests added.
- [ ] `swift test --parallel -c release` passes.
- [ ] No presentation-layer mutation of simulation state.

## Result

Implemented multicast spell modifier (N=3 copies with deterministic symmetric aim offset) backed by per-wand SplitMix64 RNG seeded from run seed + wand index.

Changes:
- Sources/SimulationCore/Session/SplitMix64.swift: public + Equatable + Sendable
- Sources/SimulationCore/Spells/WandController.swift: +rng property, +seed init (runSeed+wandIndex), +aimOffset on PendingCast (default (0,0)), applyModifier mutating with multicast case (N=3, base offsets {-2,0,+2} + jitter from rng.next()), tick() wraps pendingAimOffsets into PendingCast entries
- Sources/SimulationCore/Spells/RecipeRegistry.swift: multicast recipe after damage_plus with pattern [magicLiquid x3], flags: [.isModifier]
- AppleHost/SimulationWorker.swift: target = aim + pending.aimOffset at cast site (host only, no Metal/renderer changes)
- Tests/SimulationCoreTests/ModifierSpellTests.swift: 6 new multicast tests (copy count, determinism, RNG state, recipe match, tick integration, distinct directions)
- Tests/SimulationCoreTests/CraftingTests.swift: recipe count 16->17
- Tests/SimulationCoreTests/DiggingSpellsTests.swift: recipe count 16->17

Verification: swift test --parallel -c release = 1057 tests, all green.
No MARKETING_VERSION change. No save/replay/digest format change. No presentation-layer mutation.
