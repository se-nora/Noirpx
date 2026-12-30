---
id: shots-go-off-at-creatures
title: Make shots go off at the creature they hit
status: todo
priority: 39
complexity: 7
epic: spells-and-wands
depends: [homing-shots-steer, spell-hit-damage]
blocked-by: []
areas: [spells, sim-rules, entities, streaming, sandbox-scenarios]
runner: claude
refinement-costs: 3.21
refinement-costs-architect: 1.46
refinement-costs-manager: 1.75
---

## Why

PLAN.md pillar 2 (Spellcraft). A bomb thrown at an enemy flies through it and
goes off where it meets terrain; it hurts that enemy only if that is within the
blast radius. A firebolt leaves its fire on the wall, not on the enemy. A trigger
carrier that hits an enemy releases nothing there but later, at the wall, so the
most natural use of a trigger does not work. `Simulation.advanceProjectiles` ends
a shot at terrain and the world edge, never at a creature, and
`docs/interfaces/spells-crafting.md` states "A creature hit is not an impact".
`homing-shots-steer` changes this for homing player shots only.

## Scope

- An ordinary shot ends at the first path cell, start cell included, that lies
  in a living creature it may hit, or in the engaged boss, unless terrain stops
  it first. "May hit" is the relation rule `CreatureTick` uses today, not whether
  damage results: an immune creature stops the shot. That cell is its impact
  cell: footprint, explosion and `.onImpact` or `.onDeath` payload follow the
  normal impact route. Creatures overlapping at that cell are each hit once.
- Reuse the body list and stopping rule of `homing-shots-steer`, extended so that
  each body also says which creature shooters it stops. The run works that out;
  the simulation holds no species rules. Bodies are those at the start of the
  tick, so several shots arriving on one tick all stop at a creature the first of
  them kills. No second mechanism.
- A world-owned shot stops at any living creature. A neutral creature stops a
  player shot. A creature's shot passes the boss, which ignores it today.
- A creature's shot stops at a creature hostile to it. It never stops at its own
  shooter, nor at an ally unless `creatureFriendlyFire` is on.
- Exceptions, each pinned by a test:
  - `.piercing` shots cross creatures, hurt each once and go off where they end
    today (assumption: that is what piercing should mean).
  - `.bounce` shots keep the rule on `main`; `bouncing-fuse-charge` owns it.
  - Digging shots keep their path and still do not hit creatures.
  - Creature shots still pass through the player, as
    `creature-shot-damage-tuning` pins.
  - The shots of `skip-bolt-spell` and `rootwall-spell` keep the rules those
    goals state, if they have merged.
- A creature that is hit takes the contact damage of the shot and, as at a wall,
  the damage of its blast. The blast keeps its reach rule, measured from the
  creature's center, so a bomb on a worm's far segment may deal only its contact
  damage.
- A shot at a close enemy can now hurt the player, by its blast or by the fire or
  lava it leaves. That is intended.
- The simulation stays free of species knowledge. Bodies are derived state: not
  saved, not in the digest. A streamed tick that throws restores them like the
  owner's body cells. No RNG.
- `SaveCodec.rulesVersion` goes up by one from its value on `main`. Update
  `docs/interfaces/spells-crafting.md`.
- Showcase: a trigger shot that releases its payload at an enemy, then a bomb
  that goes off on another enemy in open air, far from any wall.
- Non-goals: new effects or sounds (`spell-impact-effects`), a new spell flag,
  knockback, sticking shots, damage values, steering.

## Acceptance

- [ ] A bomb shot at a creature in open air explodes in the first body cell it
  reaches. A wall behind, farther away than the blast radius, is unchanged.
- [ ] A firebolt that hits a creature leaves its footprint at the creature.
- [ ] A carrier with an `.onImpact` or `.onDeath` payload releases it once, at
  the creature. A timer carrier that hits a creature before its timer ends
  releases nothing, as at a wall.
- [ ] A payload released at a creature that survives hits that creature on the
  payload's first tick.
- [ ] A shot with a wall in front of the creature ends at the wall.
- [ ] Of two creatures in line only the first is hit by an ordinary shot, and
  both by a piercing one.
- [ ] A shot fired from inside a creature's body ends on its first tick. One
  fired from beside it ends on the first tick its path enters the body.
- [ ] A firebolt stops at an emberwing and takes no health by contact.
- [ ] The engaged boss stops a shot and takes one hit. A dormant boss does not.
- [ ] A creature's shot passes its shooter, its allies, the boss and the player,
  and stops at a hostile creature. With `creatureFriendlyFire` on, it stops at
  an ally too.
- [ ] Every exception above has its own test.
- [ ] One test in Cave Run and one in the Streamed Run show the rule.
- [ ] After a streamed tick that throws, the body list is the one from before the
  tick.
- [ ] Two runs with the same seed and inputs give the same digest, also with
  different worker counts.
- [ ] The time of the projectile pass with many shots and a full creature cap is
  measured before and after and stated in `## Result`.
- [ ] `## Result` reports, for bomb and gunpowder blast, the casts to kill one
  creature in open air and one standing before a wall, before and after.
- [ ] The showcase shows both events within its time box.
