---
id: oil-trail-modifier
title: A modifier that lays an oil trail behind a shot
status: todo
priority: 46
epic: spells-and-wands
depends: [shot-trails-leave-material]
blocked-by: []
areas: [spells, spell-system, sandbox-scenarios, docs-interfaces]
runner: claude
complexity: 4
refinement-costs: 4.56
refinement-costs-architect: 2.04
refinement-costs-manager: 2.52
---

## Why

Stat modifiers change only damage, weight and speed. None changes what a shot does
to the world. A trail modifier lets the player lay a fuse with one shot and light
it with the next, combining wand building with the material simulation (PLAN.md,
Spellcraft and Living material world). The fuse carries fire to oil, pitch, wood,
coal and gunpowder. It is not a creature weapon: burning oil hurts nobody today
(`burning-liquids-hurt`).

## Scope

- One new `StatModifier` case, `oil_trail`, setting the next shot's trail material
  to oil and its `.leavesTrail` flag. The trail itself, its cap and its start
  distance are the mechanism from `shot-trails-leave-material`, unchanged.
- One recipe: magic liquid directly above oil (slots 0 and 3), which matches no
  current recipe in any position. Appended at the end of the registry. Name it
  and give it `.oil` as `primaryMaterial`, so the wand editor swatch differs
  from other modifiers. Spells have no glyph art.
- On a shot that already trails, oil replaces the material: one shot, one trail.
- Mana and cooldown 0, like the other modifiers. With multicast or divide, each
  copy trails. In a payload gap, the released payload trails, not the carrier.
- The shop offers it with the other recipes; it is not in the starting wand
  pool. `SanctuaryShopSpellPinTests` never re-records its table, so give it the
  list of recipe ids the table was recorded with. Update tests that pin the
  recipe count or the last recipe.
- Bump `SaveCodec.rulesVersion`; slots and offers store ids, so the save layout
  does not change.

Out of scope: other trail materials; strength or length upgrades; new oil
behaviour; the "magic" drawing hint; burning oil damage.

## Acceptance

- [ ] The pattern crafts `oil_trail` at every position that fits the 3x3 grid, and
      no other recipe matches it.
- [ ] Before `golden_touch`, it leaves oil along the path within the cap. Before
      `lava_lob`, it leaves oil and no fire.
- [ ] In a payload gap, only the released payload trails.
- [ ] In a floor recess about as wide as the settled trail, lighting one end
      within a stated delay burns the other end, and gunpowder there explodes.
      `## Result` also reports how long a trail on an open flat floor stays
      connected (oil keeps spreading; not pass or fail).
- [ ] A cast sequence without the modifier behaves as before, RNG use included.
- [ ] Save and load keep it on the wand, queued before a shot and in a shop
      offer; `rulesVersion` is bumped.
- [ ] A new time-boxed showcase scenario lays the trail with one shot and lights
      it with the next; its fingerprint is committed.

No test here needs a generated world.

## Result

Written at delivery.
