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
## Result

Merged: `draw_many` modifier (recipe: magic liquid L shape, cells 0,3,4; 22 recipes / 65 placements) resolves the next 2 occupied wand slots in the same tick. It costs 0 mana, sets no cooldown and emits no CastEvent of its own. Cooldown slots are skipped but counted; an unaffordable spell aborts the sequence (earlier casts of the window are kept, queued modifiers dropped); modifiers carry into the window; a trailing modifier stays queued; a nested draw_many is inert but counted; a payload beyond the window is consumed by its carrier. Later slots fire as ordinary steps one castDelay later. RNG: draw_many draws nothing; fired spells draw in slot order. Implementation: `WandController.fireSlot` / `resolveDrawMany` / `SlotOutcome`. Docs: docs/interfaces/spells-crafting.md ("Draw many"). Tests: DrawManyModifierTests (29). Showcase scenario: `draw-many-volley` (durationTicks 79; firebolt and ice_shard first seen at tick 11, waterjet at tick 12), fingerprint recorded; MP4 rendered locally at .goal/showcase/draw-many-volley.mp4.

Deviations: the recipe uses the L shape {0,3,4} rather than the column {0,3,6} because CraftingTests.testRotatedAndMirroredShapesDoNotMatch forbids the column; tests and the scenario use `waterjet` because `spark_bolt` named in the goal text does not exist.

Unverified dimensions: the showcase MP4 content was not viewed; the macOS app was not launched (only a Debug build existed; no app-layer files changed); the scenario comment's tick 19/21 figures (last waterjet / ice_shard in flight) are not asserted by a test; the payload "one slot short of the window" follow-up is not asserted; determinism is proven at controller level plus the scenario fingerprint, not by a play-session replay; the tester ran `checks.sh --quick` (3926 passed, 0 failed) in place of the literal `swift test --parallel -c release`, and merge-goal.sh runs `--checks full`.

Follow-ups: `spell-multicast-consume-slots` (should reuse resolveDrawMany/SlotOutcome); a draw-many window-size goal (the window is a private constant 2 and draw_many is identified by raw id `drawManyId`; a blueprint field would be cleaner); wand UI showing which slots a window consumes; a tests-only goal for the unasserted cases above.
