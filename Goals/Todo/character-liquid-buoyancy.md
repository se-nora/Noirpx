---
id: character-liquid-buoyancy
title: Let the player sink slowly and swim up in liquid
status: todo
priority: 40
complexity: 5
epic: player
depends: [character-liquid-coupling]
blocked-by: []
areas: [character, sim-rules]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

The player falls and hops through water exactly as through air. In a pool they
should sink slowly, swim up while jump is held, and be caught by deep water after
a long fall (PLAN.md pillar 2, the player character and its tools).

## Scope

When it applies:
- The character is in liquid when more than half of its 112 body cells (57 or
  more) hold a material with `Material.isLiquid`. In level liquid that is 9 of
  its 16 rows. Half the body, not the centre cell, so one splash drop or a gap in
  the water does not switch it.
- It is judged once per tick, on the position before the vertical move and on the
  same snapshot as the collision checks. A cell that cannot be read is not liquid.
- It applies only while airborne. Walking, jumping and step-up on a pool floor
  stay as they are.
- Every liquid counts the same, lava and acid included. Their damage is separate
  and unchanged. A new liquid joins through `isLiquid`.

What it does, in place of gravity and levitation for that tick (quarter-cells per
tick, y up):
- `verticalVelocity` moves by at most 3 towards a target. The target is -2 (half
  a cell per tick down) without held jump and +4 (one cell per tick up) with it.
- Swimming costs no levitation energy and gives none back. Energy still recharges
  only on the ground, a pool floor included.
- A jump off a pool floor still starts at 12 and is then slowed by the same rule.

Edges:
- Leaving: below 57 cells the air rules apply again at once. With energy, held
  jump goes over into levitation. Without energy the player bobs at the surface.
  There is no extra exit jump.
- Fall damage: `fallStartY` keeps its rule, a fall that has slowed to
  `safeLandingSpeed` is forgotten. So deep liquid cancels a fall and shallow
  liquid does not. By a paper model of these rules with the 7 x 16 body, not a
  run, about 16 cells of depth are always enough after a fall at full speed, and
  about 12 or fewer never are. The model can be off by a cell, so measure the
  depth first: if 16 is not enough, the pool in Acceptance gets deeper.
- A status that blocks movement also blocks held jump, so the player sinks.
- The current's push (`liquidDragQ8`) stays separate and adds to this. A full
  downward current cancels swimming up.
- The entry splash does not change: on its tick the body is not yet in liquid.
- The pose while swimming up is the existing `rising`. `WitchMotion` is unchanged.

Code:
- `FixtureCharacter.advance`, with named constants for the threshold, the two
  targets and the step of 3. Cave Run and the streamed run both change.
- One new pure helper in `Sources/SimulationCore/Entities/` counts the cells of a
  `CellRect` whose material passes a test. `BodySplash.isImmersed` uses it and
  keeps its own materials and its limit of one body row (`FixtureCharacter.width`,
  7 today). `rigid-body-buoyancy` can use it for submerged volume.
- No new saved field and no format change. Bump `SaveCodec.rulesVersion`.

Left over from `character-liquid-coupling`: a test on positions that the push
moves the character at most 1 cell per tick and axis at the field maximum of
2048 Q8.

Showcase: a new scenario. The player drops from a height that would hurt into a
deep pool, sinks, swims up and leaves the water.

Out of scope: breath and drowning, creatures, rigid bodies, density per liquid,
sideways drag, new poses or sounds.

## Acceptance

- [ ] In a deep pool a falling character settles at -2, and with held jump at +4.
      In air the same character still reaches -12 and levitates as before.
- [ ] 56 liquid body cells follow the air rules and 57 the liquid rules. A
      grounded character with 112 liquid cells walks, jumps and steps up as in air.
- [ ] Each material with `isLiquid` gives the same movement. The test loops over
      `Material.allCases`. Steam, fire and sand give none.
- [ ] Held jump in liquid leaves the levitation energy unchanged. With energy the
      character rises out of the pool. With none it stays at the surface for 300
      ticks, and it regains energy after landing on the floor.
- [ ] A fall of 60 cells into a pool 16 deep costs no health. The same fall into
      4 cells of liquid costs what the bare floor costs.
- [ ] A stunned character with jump held sinks.
- [ ] At a flow of 2048 Q8 on either axis the push alone moves the character at
      most 1 cell per tick.
- [ ] The existing `BodySplash` tests pass unchanged.
- [ ] Cave Run and a streamed run, saved in mid-swim and loaded, continue with
      identical digests. Replays agree at every worker count.
- [ ] The showcase test proves landing without damage, sinking, swimming up and
      leaving inside the time box.
- [ ] `rulesVersion` is bumped. Moved goldens and fingerprints are recorded again
      with the reason. `docs/interfaces/character.md` states the rule and numbers.

## Result
