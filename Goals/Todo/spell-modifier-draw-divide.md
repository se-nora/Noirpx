---
id: spell-modifier-draw-divide
title: DrawMany/DivideBy slot-sequence modifiers
status: planning
priority: 30
track: noita
depends: [spell-modifier-multicast]
blocked-by: []
areas: [spells, sim-rules]
group: spell-modifiers
---

## Why

DrawMany (draw next N spells as modifiers on the following spell) and DivideBy (split the next spell into N copies) complete the Noita modifier vocabulary. They manipulate wand slot sequences rather than projectile payloads, complementing trigger/timer/death.

## Scope

- Add `draw_many` and `divide_by` recipes to `RecipeRegistry.standard` with `flags: [.isModifier]`, `cooldownTicks: 0`, `manaCost: 0`.
- `draw_many` (N = configurable, first slice N = 2): when encountered in the cast sequence, reads the next N spells as modifiers and queues them to apply to the following non-modifier spell. Consumes those slots from the sequence.
- `divide_by` (N = 2): when encountered, the following non-modifier spell is spawned N times (like multicast but slot-sequence based, no aim spread).
- `WandController.tick()` supports modifier lookahead: when a `draw_many`/`divide_by` modifier is queued, peek ahead in wand slots to collect the spells it consumes.
- Deterministic: no RNG consumed by draw_many/divide_by (pure slot manipulation).
- Tests: draw_many applies N spells as modifiers to the carrier; divide_by spawns N copies; slot consumption advances sequence correctly; determinism.

Out of scope: Trigger/Timer/Death payloads (separate sub-goal), wand UI, aim-spread divide_by.

## Acceptance

- [ ] `draw_many` with N=2: next 2 spells applied as modifiers to the following spell; test asserts combined stats.
- [ ] `divide_by` with N=2: following spell spawned twice; test asserts 2 projectiles.
- [ ] Slots consumed by draw_many/divide_by advance the cast sequence correctly (no re-firing consumed spells).
- [ ] Same seed + wand + inputs = bit-identical (deterministic, no RNG).
- [ ] New draw_many/divide_by recipes resolve in `RecipeRegistry`.
- [ ] `swift test --parallel -c release` passes.
- [ ] No presentation-layer mutation of simulation state.