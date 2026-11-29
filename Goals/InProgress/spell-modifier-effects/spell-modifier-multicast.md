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
