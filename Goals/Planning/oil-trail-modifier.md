---
id: oil-trail-modifier
title: A modifier that lays an oil trail behind a shot
status: planning
priority: 46
track: noita
depends: [shot-trails-leave-material]
blocked-by: []
areas: [spells, spell-system, sandbox-scenarios]
runner: claude
complexity: 4
---

## Why

Stat modifiers change only damage, weight and speed. None changes what a shot does
to the world. A trail modifier lets the player lay a fuse with one shot and light
it with the next, combining wand building with the material simulation (PLAN.md,
Spellcraft and Living material world).

## Scope

- One new wand modifier that gives the next shot a capped oil trail, using the
  mechanism from `shot-trails-leave-material`.
- One crafting recipe with its glyph and name. Suggested pattern: magic liquid
  directly above oil (slots 0 and 3), which no current recipe uses.
- Purpose: fuel to ignite, and a slick to spread fire to creatures.

Out of scope: other trail materials; trail strength or length upgrades; new oil
behaviour.

Open for refinement:
- what happens on a shot that already trails (replace or keep);
- mana cost and cast delay;
- how it combines with multicast, divide and payload carriers;
- shop and reward availability;
- whether the flag's "magic" drawing hint changes how the shot looks.

## Acceptance

- [ ] The pattern crafts the modifier, shifted within the 3x3 grid as other shapes
      are, and collides with no existing recipe.
- [ ] A headless test casts it before a plain shot and finds oil along the path,
      within the cap.
- [ ] Lighting one end of the trail carries fire to the other end on flat ground.
- [ ] A cast sequence without the modifier behaves as before.
- [ ] A save and load keeps the modifier on the wand; `rulesVersion` is bumped.
- [ ] A showcase scenario lays the trail and ignites it; its fingerprint is
      committed.
