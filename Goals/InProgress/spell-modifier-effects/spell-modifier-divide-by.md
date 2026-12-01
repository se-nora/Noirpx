---
id: spell-modifier-divide-by
title: Divide By modifier splits projectile with spread
status: inprogress
priority: 25
track: noita
depends: [spell-modifier-multicast]
blocked-by: []
areas: [spell-system]
group: spell-modifiers
---

## Why

Divide By splits a carrier into several copies fanned out on cast. It reuses
the per-wand RNG and `aimOffset` plumbing landed by `spell-modifier-multicast`,
so it is a thin follow-up that adds another core Noita modifier.

## Scope

- Implement `divide_by` in `WandController.applyModifier`: return N copies
  (N = 3 for the first slice) of the carrier blueprint with symmetric
  perpendicular aim offsets `{-1, 0, +1}` cells relative to the aim direction,
  using the per-wand `SplitMix64` for deterministic jitter.
- Reuse `PendingCast.aimOffset` and the host-side offset application from
  `spell-modifier-multicast`.
- Add the `divide_by` recipe to `RecipeRegistry.standard` with
  `flags: [.isModifier]`.
- Unit tests for copy count, perpendicular fan geometry, and RNG determinism.

Out of scope: on-impact split (spawning copies when the carrier dies) —
belongs to payload/chaining work; payloads; wand UI.

## Acceptance

- [ ] `divide_by` spawns N copies with an observable perpendicular fan vs. a
      single cast; test asserts copy count and distinct aim directions.
- [ ] Same seed + wand + inputs = bit-identical fan (deterministic replay
      test).
- [ ] `divide_by` recipe resolves in `RecipeRegistry` and matches after base
      recipes.
- [ ] Existing `WandControllerTests` pass; new divide_by tests added.
- [ ] `swift test --parallel -c release` passes.
- [ ] No presentation-layer mutation of simulation state.
