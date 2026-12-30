---
id: skip-bolt-spell
title: Add Skip Bolt, a spell that moves the caster to where it ends
status: todo
priority: 48
complexity: 7
epic: spells-and-wands
depends: []
blocked-by: []
areas: [spells, sim-rules, character, entities, streaming, audio]
runner: claude
refinement-costs: 7.97
refinement-costs-architect: 2.37
refinement-costs-manager: 4.89
refinement-costs-po: 0.71
---

## Why
PLAN.md pillar 2 (spellcraft). The recipes in `RecipeRegistry` damage, dig or
place material. None moves the caster, so a spell cannot get the player out of a
pit, across lava or up to a ledge.

## Scope
One goal: the spell without the move does nothing.

Recipe and numbers
- New recipe `skip_bolt`, "Skip Bolt", appended last in the registry (tests pin
  earlier positions): water, magic liquid, water in one row, magic liquid under
  the middle.
- Named constants, not playtested: `skipBoltManaCost = 35`,
  `skipBoltCooldownTicks = 60`, `skipBoltBacktrackCells = 8`,
  `skipBoltSpeed = 512` (2 cells per tick), `skipBoltRangeCells = 96`, gravity 0.
  It is the first spell with a range, so an open-sky shot moves the caster within
  the cooldown; `ProjectileRangeTests` exempts it by name.

Flight and end
- The bolt flies through gas, fire, liquid and creatures. It ends at a blocking
  cell, at the world edge, at its range, on leaving the resident area, or at a
  diagonal step between two blocking cells. A range end in mid-air moves the
  caster there, and they fall.
- From its last open cell, go back along the flown path cell by cell, at most
  `skipBoltBacktrackCells`, across earlier ticks if needed. At each cell try
  every body position that contains that cell, in one fixed order, closest to
  centred first. The first one whose cells are all non-blocking, in bounds and
  resident is the target. With none, the character stays. Body size comes from
  `FixtureCharacter.width` and `height`.
- On arrival, velocity, movement remainders and the fall start reset; perks and
  levitation stay. The move happens after the world tick and before the
  character's next step, in both runs. Arriving in lava or acid, or overlapping a
  creature, is allowed and hurts as usual.

Effects
- It damages neither creatures nor terrain and does not provoke creatures or the
  boss: its path is left out of `lastProjectilePaths`.
- If several end on one tick, the highest projectile id alone decides, even if
  it has no fitting place. Nothing happens once the run is over or the level is
  complete.
- Once the boss door has shut, a bolt never moves a character from inside the
  arena to outside it. Judge this when the bolt ends.
- A cast that moves nobody still costs mana and cooldown.
- Only the player's bolts move anyone; a Skip Bolt released as a payload of the
  player's shot counts. Creature casters never get the spell. Each copy from a
  modifier counts as a bolt. Damage modifiers change nothing; speed modifiers
  work as they do on other bolts.

Wiring
- Mark the behaviour with a new field on `ProjectileBlueprint`
  (`ProjectileBlueprint.Flags` has no free bit). Keep one shared fit function and
  one relocate function on `FixtureCharacter`, and move the witch rig with it.
- The bolt draws through the existing projectile pass, from a `primaryMaterial`
  no other castable bolt uses, so the player can follow it.
- Add a `spellCast-skip_bolt` sound entry that reuses an existing take.
- Cave Run and Streamed Run behave the same. iOS casting arrives with
  `touch-wand-casting`.
- The shop offers every recipe, so seeded shop offers change; update the pins and
  the recipe-count pins. Bump `SaveCodec.rulesVersion`. Update
  `docs/interfaces/spells-crafting.md`.
- Showcase: a new scenario. The character stands on a ledge, casts at the far
  ledge or wall beyond a lava pool wider than a jump, and gives no movement or
  levitation input.
- Out of scope: other new spells, a targeting preview, camera effects, new audio
  assets, teleport materials (`material-teleport-polymorph`), recoil
  (`recoil-application`).

## Acceptance
- [ ] Crafting the shape yields Skip Bolt at both offsets, and no other recipe
  matches it.
- [ ] In both runs, casts at open ground, a wall, a ceiling and a flat floor or
  ledge top, including a shallow shot of 1 down in 4 across, move the character
  beside the impact, and no body cell overlaps a blocking cell. If the backtrack
  limit is too small for this, the constant changes, not this criterion.
- [ ] A one-cell wall and a diagonal corner gap are never crossed. With no
  fitting place within the limit, or only a non-resident one, the character does
  not move.
- [ ] A bolt crosses gas, fire and liquid. A range end in mid-air moves the
  character there.
- [ ] A bolt crossing a creature or the boss neither hurts nor provokes it, and
  changes no cell.
- [ ] A character that was falling fast arrives with zero velocity. Its next step
  starts from rest, and a later landing counts only the fall from the arrival
  height.
- [ ] Two bolts ending on one tick give the same position on repeated runs and
  across worker counts, decided by the higher id.
- [ ] A payload-released Skip Bolt from the player's shot moves the player. One
  owned by the world or a creature, or ending after death, moves nobody.
- [ ] With the boss door shut, a bolt ending outside the arena leaves a character
  inside it where they are.
- [ ] Save and load keep the spell in its slot, in both runs. From a save with no
  bolt in flight, the same inputs give the same character position and digest. A
  bolt in flight is not saved, so it moves nobody after a load.
- [ ] The showcase test asserts that the character ends standing beyond the lava
  with full health and never touched it.

## Result

Written at delivery.
