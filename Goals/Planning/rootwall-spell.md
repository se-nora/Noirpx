---
id: rootwall-spell
title: A spell that grows a wooden wall between the witch and a threat
status: planning
priority: 43
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [spells, sim-rules, persistence-core, sandbox-scenarios]
---

## Why

No recipe in `RecipeRegistry` protects her or builds terrain ahead of her. Ice
Shard places ice only where it hits something, and ice falls, so it cannot
hold a wall or a ledge. PLAN.md pillars 2 (Spellcraft) and 5 (survival kit).

## Scope

- A new craftable spell, Rootwall. Casting it forms a short thin wall of the
  existing `wood` material about 6 cells ahead of her in the aim direction, or
  against the first solid cell if that is nearer.
- The wall lies across the aim: upright for a mostly sideways cast, flat for a
  mostly vertical one, so a downward cast in the air makes a foothold. About 2
  cells thick and 9 long.
- It writes only into empty cells, never into her body or a living creature's.
- It is ordinary wood: it stays where it is placed, stops non-piercing shots
  and creature sight, burns, and is removed by blasts and acid. Her own shots
  stop at it too. No new material, no special lifetime, no change to wood.
- Its cooldown and mana cost prevent keeping a fresh wall up continuously.
- Its recipe pattern matches no existing recipe in any shifted placement. It is
  not added to `WandFactory.startingSpellPool`, so starting wands are unchanged.
- It works in both runs. State what each existing modifier does to it. Surfaces
  on `main` that list every spell (recipes, glyphs) include it.
- Out of scope: other new spells, creatures casting it, piercing shot rules,
  falling of cut-free terrain, sounds.

If the owner later chooses that cut-free terrain falls
(`detached-terrain-spike`), the foothold in open air needs another look.

## Acceptance

- [ ] A test crafts it from its recipe, including shifted placements, and every
      existing recipe still crafts the same spell.
- [ ] Tests: a sideways cast leaves an upright wall ahead of her and a downward
      cast in open air a flat one; no occupied cell is overwritten; after 300
      ticks with no fire or blast every wall cell is where it formed.
- [ ] A test: a creature shot already flying at her stops at the wall and does
      not damage her, and a ranged creature behind the wall does not fire.
- [ ] Tests: fire against the wall sets it alight and it burns away; a blast
      removes cells of it.
- [ ] A test casts it with each modifier and checks the stated result.
- [ ] A save round trip with the spell on a wand and a cast in flight continues
      with an equal digest.
- [ ] A showcase scenario `rootwall-blocks-shot` shows the cast and the blocked
      shot, with a test that both happen within the time box.

## Result
