---
id: shots-go-off-at-creatures
title: Make shots go off at the creature they hit
status: planning
priority: 39
complexity: 6
track: noita
depends: [homing-shots-steer, spell-hit-damage]
blocked-by: []
areas: [spells, sim-rules, entities, streaming, sandbox-scenarios]
runner: claude
---

## Why

PLAN.md pillar 2 (Spellcraft). A bomb thrown at an enemy flies through it and
goes off at the wall behind. A firebolt leaves its fire on the wall, not on the
enemy. A trigger carrier that hits an enemy releases nothing there, so the most
natural use of a trigger does not work. `Simulation.advanceProjectiles` ends a
shot at terrain and the world edge, never at a creature, and
`docs/interfaces/spells-crafting.md` states "A creature hit is not an impact".
`homing-shots-steer` changes this for homing player shots only.

## Scope

- An ordinary shot ends at the first path cell, start cell included, that lies
  in a living creature it can hurt, or in the engaged boss, unless terrain stops
  it first. That cell is its impact cell: footprint, explosion and `.onImpact`
  payload follow the normal impact route.
- Reuse the body list and stopping rule that `homing-shots-steer` hands to the
  simulation. No second mechanism.
- A neutral creature stops a player shot, as in that goal.
- A creature's shot stops at a creature hostile to it. It never stops at its own
  shooter, nor at an ally unless `creatureFriendlyFire` is on.
- Exceptions, each pinned by a test:
  - `.piercing` shots cross creatures, hurt each once and go off where they end
    today (assumption: that is what piercing should mean).
  - `.bounce` shots keep the rule on `main`; `bouncing-fuse-charge` owns it.
  - Digging shots keep their path.
  - Creature shots still pass through the player, as
    `creature-shot-damage-tuning` pins.
  - The shots of `skip-bolt-spell` and `rootwall-spell` keep the rules those
    goals state, if they have merged.
- A creature that is hit takes the contact damage of the shot and, as at a wall,
  the damage of its blast. `## Result` reports casts to kill for bomb and
  gunpowder blast before and after.
- A blast at a close enemy can now hurt the player. That is intended.
- The simulation stays free of species knowledge. Bodies are derived state: not
  saved, not in the digest. No RNG.
- `SaveCodec.rulesVersion` goes up by one from its value on `main`. Update
  `docs/interfaces/spells-crafting.md`.
- Showcase: a trigger shot that releases its payload at an enemy, then a bomb
  that goes off on another enemy in open air, far from any wall.
- Non-goals: new effects or sounds (`spell-impact-effects`), a new spell flag,
  knockback, sticking shots, damage values, steering.

## Acceptance

- [ ] A bomb shot at a creature in open air explodes in the first body cell it
  reaches and leaves the wall behind untouched.
- [ ] A firebolt that hits a creature leaves its footprint at the creature.
- [ ] A trigger carrier with an `.onImpact` payload releases it once, at the
  creature. A timer carrier that hits first does not release a second time.
- [ ] A shot with a wall in front of the creature ends at the wall.
- [ ] Of two creatures in line only the first is hit by an ordinary shot, and
  both by a piercing one.
- [ ] A shot fired from inside or beside a creature's body ends on that tick.
- [ ] The engaged boss stops a shot and takes one hit. A dormant boss does not.
- [ ] A creature's shot passes its shooter, its allies and the player, and stops
  at a hostile creature.
- [ ] Every exception above has its own test.
- [ ] One test in Cave Run and one in the Streamed Run show the rule.
- [ ] Two runs with the same seed and inputs give the same digest, also with
  different worker counts.
- [ ] The time of the projectile pass with many shots and a full creature cap is
  measured before and after and stated in `## Result`.
- [ ] The showcase shows both events within its time box.
