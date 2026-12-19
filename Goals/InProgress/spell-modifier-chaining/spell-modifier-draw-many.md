---
id: spell-modifier-draw-many
title: DrawMany consumes N following slots in one cast
status: inprogress
priority: 31
complexity: 6
track: noita
depends: [spell-modifier-payloads]
blocked-by: []
areas: [spell-system]
runner: claude
group: spell-modifier-chaining
---

## Why

DrawMany is the slot-sequence half of chaining named in the `spell-modifier-chaining` parent goal. It generalizes the modifier queue so N following slots (modifiers and spells) resolve in a single cast instead of one spell per cast. `double_cast` (already landed) is the duplicator; DrawMany is the consumer that pulls the next N occupied slots into the current cast so modifiers drawn apply to spells drawn after them — same chaining semantics, wider window.

## Scope

Add `draw_many` (N = 2 for the first slice) to `WandController.applyModifier`/wand wiring:
- When reached in the slot sequence, consume the next N occupied slots into the current cast.
- Drawn modifiers queue and apply to the next drawn non-modifier spell.
- Drawn spells spawn as `PendingCast`s in the same tick.
- Mark consumed slots (no re-cast next tick); cleared on `cancelCast`/sequence end, same lifecycle as payload slot skipping.
- Does not duplicate blueprints; `double_cast` remains the duplicator.

Recipes:
- Add `draw_many` recipe to `RecipeRegistry.standard` with `flags: [.isModifier]`.

Out of scope: true multi-slot multicast (follow-up goal `spell-multicast-consume-slots`, depends on `spell-modifier-draw-many`), divide_by, wand UI.

## Acceptance

- [ ] Wand `[draw_many, firebolt, spark_bolt]` yields both spells as `PendingCast`s in the same tick and both slots consumed (not re-cast next tick).
- [ ] A modifier inside the drawn window applies to the drawn spell that follows it.
- [ ] Drawn spells beyond the window are not consumed.
- [ ] `draw_many` recipe resolves in `RecipeRegistry` and matches after base recipes.
- [ ] Same seed + wand + inputs = bit-identical cast result (deterministic replay test).
- [ ] Existing `WandControllerTests` pass; new draw_many tests added.
- [ ] `swift test --parallel -c release` passes.
- [ ] No presentation-layer mutation of simulation state.