---
id: rootwall-spell
title: A spell that grows a wooden wall between the witch and a threat
status: todo
priority: 43
complexity: 6
epic: spells-and-wands
depends: []
blocked-by: []
areas: [spells, sim-rules, persistence-core, sandbox-scenarios, entities, audio, streaming]
refinement-costs: 8.69
refinement-costs-architect: 3.32
refinement-costs-manager: 4.69
refinement-costs-po: 0.68
---

## Why

No recipe in `RecipeRegistry` protects her or builds terrain ahead of her. Ice
Shard places ice only where it hits something, and ice falls, so it cannot
hold a wall or a ledge. With Rootwall she can stop a shot, break a creature's
line of sight, or make a foothold in open air. It is a brief shield, not lasting
cover: it is wood, and fire takes it. PLAN.md pillars 2 (Spellcraft) and 5
(survival kit).

## Scope

The spell:

- A new craftable spell, Rootwall, made from three wood in a vertical column.
  It is appended last in `RecipeRegistry` and is not added to
  `WandFactory.startingSpellPool`, so starting wands are unchanged.
- 30 mana, 90 ticks cooldown (named constants, not playtested). One cast per
  cooldown from a slot; mana is not meant to be the limit.
- It works in the Cave Run and the Streamed Run.

The cast:

- A shot without gravity and with a short range that places its wall where the
  flight ends: at exactly its range, or against a nearer solid cell. Range
  expiry places no footprint today and every `ProjectileBlueprint.Flags` bit is
  used, so this needs a new blueprint field.
- The flight itself neither damages nor provokes a creature it crosses: its
  path is not recorded as a damaging projectile path.

The wall:

- Sizes derive from the witch's box, never from literals, because the box is
  growing from 5 x 9 to 7 x 16 (`larger-witch-body`, not a dependency): range
  `height / 2 + 3`, length `height + 2`, 2 cells thick. This fits the 37-cell
  footprint cap at both sizes.
- It lies across the aim, chosen by the shot's dominant velocity axis (an exact
  diagonal is upright): upright for a sideways cast, flat for a vertical one.
  Its far face is the last open cell and the thickness grows back toward her.
- It writes only into empty cells, never into her box or a living creature's or
  boss's body. Today's footprint code excludes only her body and overwrites
  occupied cells.
- It is ordinary existing `wood`: no new material, no special lifetime, no
  change to wood. It stays where placed, blocks creature sight, burns, and is
  removed by blasts, acid and digging creatures. It stops every shot, piercing
  ones and her own included; only the digging bolt passes.
- Accepted limit: most creature shots are firebolts. The first one is stopped
  but holes the wall and sets it alight.

Modifiers keep what today's code does, with no special cases. The wall forms
with every one of them attached:

- `damage_plus`: no effect. `heavy_shot`: slower shot, same wall.
- `speed_up`: faster shot, and the wall forms 2 cells nearer.
- `double_cast`: the second copy adds nothing. `multicast`, `divide_by`: the
  copies overlap into one ragged wall. `draw_many`: no change to the wall.
- `trigger`: the payload releases only if the shot hits something, not at range
  end. `timer`: never releases, the flight is too short. `death`: releases at
  the wall (a fire payload burns it).
- As a payload, it starts at the carrier's release cell along the carrier's
  velocity; after a trigger hit it fills only the empty cells around that cell.

Surfaces that move with a new recipe:

- Recipe count pins (`ModifierSpellTests`, `CraftingTests`,
  `DiggingSpellsTests`), `ProjectileRangeTests` (two tests assume no recipe has
  a range), and the seeded shop offer pins (`SanctuaryShopSpellPinTests`,
  `SanctuaryTests`).
- A sound entry reusing an existing take (`SoundCatalogTests` requires one per
  castable spell): `AudioManifest.json`, `scripts/bundle-sfx-assets.sh` and its
  test.
- The spell name and glyph wherever `main` lists spells.
- `SaveCodec.rulesVersion` takes the next free number (36 today), because shop
  offers change. No save layout or digest format change.
- `docs/interfaces/spells-crafting.md` and the `rulesVersion` mentions in
  `docs/interfaces/`.

`skip-bolt-spell` touches the same places (recipe appended last, new blueprint
field, range-end handling, unrecorded flight path, pins, `rulesVersion`).
Whichever lands second builds on the first and re-records the pins.

Out of scope: other new spells, creatures casting it, piercing shot rules,
falling of cut-free terrain, new audio assets.

If the owner later chooses that cut-free terrain falls
(`detached-terrain-spike`), the foothold and a wall in open air need another
look.

## Acceptance

Tests take sizes from the witch's box, never literals.

- [ ] A test crafts it from three wood in a column, in each of the three
      columns, and every existing recipe still crafts the same spell.
- [ ] Tests: in open air a sideways cast leaves an upright wall and a downward
      or upward cast a flat one, of the derived length and thickness at the
      derived range; an exact diagonal gives an upright wall.
- [ ] A test: a cast at a solid surface nearer than the range forms the wall
      against it.
- [ ] Tests: only cells that were empty change, and none lies in her box or in
      a living creature's or boss's body, with a creature standing where the
      wall forms, in both runs.
- [ ] A test: with no fire, blast, acid or digging, every wall cell is where it
      formed after 300 ticks.
- [ ] A test: the flight crossing a creature neither damages nor provokes it.
- [ ] A test: a downward cast at the top of a jump ends with her standing on
      the wall, unhurt.
- [ ] A test: the first creature shot to reach the intact wall ends there, and
      standing still she takes no damage from that shot through the wall's
      burn-out.
- [ ] A test: while the unburnt wall crosses its line to her, a ranged creature
      starts no new wind-up.
- [ ] Tests: fire against the wall sets it alight and it burns away; a blast
      removes cells of it.
- [ ] A test: a second cast from the same slot inside the cooldown places
      nothing.
- [ ] Tests cast it with each modifier, and as a payload, and check the stated
      result.
- [ ] Tests: with the spell on a wand a cast forms the wall in the Cave Run and
      the Streamed Run, including across a chunk border, at negative
      coordinates and at the world edge.
- [ ] Crafting it shows the name "Rootwall" and its glyph wherever spells are
      listed, the shop offer included (a test, or a named picture that is opened
      and looked at).
- [ ] A test: with no shot in flight, a save with the spell on a wand and a
      placed wall loads and continues with an equal digest (a shot in flight is
      not saved).
- [ ] A showcase scenario `rootwall-blocks-shot` shows the cast and the blocked
      shot, with a test that both happen within the time box.

## Result
