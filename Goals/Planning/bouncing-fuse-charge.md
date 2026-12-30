---
id: bouncing-fuse-charge
title: Add a bouncing fuse charge and reflect shots correctly off flat ground
status: planning
priority: 42
track: noita
depends: []
blocked-by: []
areas: [spells, sim-rules]
runner: claude
---

## Why

The projectile `bounce` flag works and is tested, but no shipped spell uses it,
so the player never sees a ricochet. The reflection also reads only the step
direction: a shot that moves diagonally into a flat floor reverses both axes and
comes back toward the thrower. That was found by reading
`ProjectileEntity.advance`; no test reproduces it yet.

## Scope

- Reflection flips the axis of the face that was hit, decided from the two
  neighbouring cells of the step. A flat floor or ceiling flips only the
  vertical velocity, a wall only the horizontal. A lone corner cell flips both,
  as today.
- Each bounce loses speed (first value: keeps three quarters), so a charge
  settles instead of bouncing higher or sinking into the ground. Today the shot
  is placed inside the cell it hit.
- One new craftable projectile spell, with an original name: thrown in an arc
  under gravity, bounces, and explodes when its fuse runs out. Fuse, radius,
  mana and cooldown are named first values. Its recipe shape must not collide
  with any other recipe, including shifted placements in the 3 x 3 grid.
- Bump `SaveCodec.rulesVersion` (the recipe list also changes seeded shop rolls).
- Showcase: a new scenario that throws the charge along a corridor, over flat
  floor and off a wall, to its explosion.

Out of scope: `leavesTrail`, homing (`homing-shots-steer`), impact effects
(`spell-impact-effects`), bouncing modifiers, bouncing on creatures.

## Acceptance

- [ ] A test throwing a shot diagonally at a flat floor shows the horizontal
      direction unchanged and the vertical reversed. The same for a wall and a
      ceiling with the axes swapped as needed.
- [ ] The lone corner cell case still reverses both.
- [ ] On a flat floor each bounce apex is no higher than the one before, and for
      the whole fuse the charge never passes below the floor surface row.
- [ ] The charge explodes when the fuse ends, both in the air and at rest.
- [ ] Crafting the recipe yields the spell in every allowed grid placement, and
      no other recipe matches it.
- [ ] Two runs with the same seed and inputs give the same digest.
- [ ] The showcase scenario shows at least two bounces and the explosion within
      its time box.
