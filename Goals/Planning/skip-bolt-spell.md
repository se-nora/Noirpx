---
id: skip-bolt-spell
title: Add Skip Bolt, a spell that moves the caster to where it ends
status: planning
priority: 48
complexity: 6
track: noita
depends: []
blocked-by: []
areas: [spells, sim-rules, player, streaming]
runner: claude
---

## Why
PLAN.md pillar 2 (spellcraft). The recipes in `RecipeRegistry` damage, dig or
place material. None moves the caster, so a spell cannot get the player out of a
pit, across lava or up to a ledge.

## Scope
- New recipe `skip_bolt`, "Skip Bolt": a 3x3 shape no other recipe matches, from
  materials a Cave Run player can discover.
- Named constants, not playtested: `skipBoltManaCost = 35`,
  `skipBoltCooldownTicks = 60`, `skipBoltBacktrackCells = 8`, range and speed
  close to the firebolt's.
- Wherever the bolt ends (hit or out of range), the character moves to the
  nearest place back along its path, within the backtrack limit, where the whole
  body fits. With no such place, or a target that is not resident, the character
  stays.
- Velocity and fall distance restart from zero. A fall after arriving hurts as
  usual. Arriving in lava or acid is allowed and hurts as usual.
- It never passes a blocking cell, so sealed walls still stop it.
- It damages neither creatures nor terrain. If several end on one tick, the
  highest projectile id wins. Nothing happens once the run has ended.
- Only the player's casts move anyone. Creature casters never get the spell.
- `ProjectileBlueprint.Flags` has no free bit. How to add the behaviour is the
  implementer's choice; the unused `friendlyFire` flag and its tests may go.
- Cave Run and Streamed Run behave the same. iOS casting arrives with
  `touch-wand-casting`.
- The shop offers every recipe, so seeded shop offers change; update the pins.
  Bump `SaveCodec.rulesVersion`.
- Showcase: a new scenario where the character skips across a lava pool.
- Out of scope: other new spells, a targeting preview, camera effects, teleport
  materials (`material-teleport-polymorph`), recoil (`recoil-application`).

## Acceptance
- [ ] Crafting the shape yields Skip Bolt at every offset that fits, and no other
  recipe matches it.
- [ ] A cast at open ground moves the character so no body cell overlaps a
  blocking cell, in both runs.
- [ ] A one-cell wall is never crossed. With no fitting place the character does
  not move.
- [ ] After arriving the character has zero velocity and no earlier fall
  distance.
- [ ] Two bolts ending on one tick give the same position on repeated runs and
  across worker counts.
- [ ] Save and load keep the spell in its slot; the same inputs replay to the
  same position and digest.
- [ ] The showcase scenario asserts the character ends beyond the lava without
  contact.

## Result

Written at delivery.
