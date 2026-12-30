---
id: bouncing-fuse-charge
title: Add a bouncing fuse charge and reflect shots correctly off flat ground
status: todo
priority: 42
complexity: 6
epic: spells-and-wands
depends: []
blocked-by: []
areas: [spells, sim-rules]
runner: claude
refinement-costs: 3.51
refinement-costs-architect: 1.88
refinement-costs-manager: 1.63
---

## Why

The projectile `bounce` flag works and is tested, but no shipped spell uses it,
so the player never sees a ricochet (PLAN.md pillar 2, Spellcraft). The
reflection also reads only the step direction, so a shot moving diagonally into
a flat floor reverses both axes and comes back toward the thrower. That was
found by reading `ProjectileEntity.advance`; no test reproduces it yet.

## Scope

- Reflection uses the two cells beside a diagonal step. Only the vertical
  neighbour solid: flip the vertical velocity. Only the horizontal neighbour
  solid: flip the horizontal. Both (inner corner) or neither (lone corner): flip
  both. Straight steps flip their own axis, as today.
- A bounce leaves the shot in the last free cell before the hit (today it is
  placed inside the cell it hit). `lastBounceCell` stays the cell that was hit.
- A bounce reflects the velocity used for that tick's move (before gravity was
  added) and keeps three quarters of both components, truncated toward zero.
  After a bounce, a component whose magnitude is at or below a named threshold
  (first value: four times the shot's gravity, so zero-gravity shots are
  unaffected) becomes zero, so the charge comes to rest.
- Shots with `.bounce` do no contact damage to creatures or the boss and fly
  through them; only their blast hurts. Damage modifiers therefore add nothing.
- `ProjectileBlueprint` gets an optional fuse in ticks that sets the lifetime,
  whatever the speed or `maxRange`. All eight flag bits are used, so it is a
  field. Existing spells have none and are unchanged.
- New spell `ricochet_charge`, "Ricochet Charge": gunpowder in slots 0, 1 and 2,
  slime in slot 4; flags bounce, explosive and piercing, so liquids, gas and
  fire do not set it off. First values: speed 512, gravity 32, fuse 150 ticks,
  radius 4, power 140, mana 30, cooldown 90. Its blast hurts the thrower, as the
  bomb's does. Insert it just before `dig_bolt` in the recipe list. Its recipe
  must not collide with any other, shifted placements in the 3 x 3 grid
  included.
- Update the recipe counts (23 recipes, 67 placements) in tests and
  `docs/interfaces/spells-crafting.md`. `SanctuaryShopSpellPinTests` keeps its
  table and gets the 22 recorded ids as a literal list. Bump
  `SaveCodec.rulesVersion` with its pins (the recipe list also changes seeded
  shop rolls); the save layout and `digestVersion` stay.
- Showcase: a new scenario that throws the charge along a corridor, over flat
  floor and off a wall, to its explosion.

Out of scope: `leavesTrail`, homing (`homing-shots-steer`), impact effects
(`spell-impact-effects`), a bounce modifier, bouncing on creatures, a new sound
(the generic cast cue plays).

## Acceptance

- [ ] A shot moving diagonally into a flat floor keeps its horizontal direction
      and reverses its vertical one. The same for a ceiling, and for a wall with
      the axes swapped.
- [ ] A lone corner cell and an inner corner each reverse both.
- [ ] After every bounce the shot is in a non-solid cell and neither velocity
      component is larger in magnitude than before it.
- [ ] On a flat floor no bounce apex is higher than the one before, and the
      charge never enters the floor. After a 45-degree throw on a flat floor the
      charge's cell does not change during the last 30 ticks of its fuse.
- [ ] The charge explodes exactly when its fuse ends, in the air and at rest,
      and also with `speed_up` applied. Water in its path does not set it off.
- [ ] A creature overlapping the charge loses no health before the explosion and
      is hurt by it.
- [ ] A bouncing carrier with an `.onImpact` payload still releases it at its
      first bounce.
- [ ] Crafting the recipe yields the spell in both placements, and no other
      recipe matches either.
- [ ] The recorded shop table passes unchanged against its 22 recorded ids.
- [ ] Two runs with the same seed and inputs give the same digest.
- [ ] The showcase scenario shows at least two bounces and the explosion within
      its time box.
