---
id: homing-shots-steer
title: Make homing shots turn toward enemies
status: todo
priority: 38
complexity: 7
epic: spells-and-wands
depends: []
blocked-by: []
areas: [spells, sim-rules, entities, streaming]
runner: claude
refinement-costs: 3.51
refinement-costs-architect: 1.88
refinement-costs-manager: 1.63
---

## Why

The shipped spell `magic_missile` carries the `homing` flag
(`RecipeRegistry.swift`), but no code acts on it, so it flies straight. Shots
that seek their target are a core wand behaviour in the genre (PLAN.md pillar 2,
Spellcraft).

## Scope

- A player-owned `.homing` shot steers each tick, before it moves, toward the
  nearest enemy within 48 cells (Chebyshev distance, shot cell to body center).
  Enemies are living creatures that are hostile to the player or provoked (the
  existing `isPlayerCandidate` rule in `CreatureTick`, reused, not copied), and
  the boss while engaged. A dormant boss ignores hits and is not a target.
- Ties: lowest creature id first; a creature before the boss. The target is
  chosen again every tick.
- Wanted velocity: the direction to the target's center, scaled so its larger
  component equals the shot's launch speed. Each velocity component moves toward
  it by at most 1/8 of launch speed per tick (at least 1; 128 in Q8 for
  `magic_missile`). Integer arithmetic only. If the shot is in the target's
  center cell, or has no target, it keeps its velocity.
- No line of sight: terrain stops the shot as it does today.
- A player-owned homing shot ends at the first path cell, start cell included,
  that lies in a living creature or the engaged boss, unless terrain stops it
  first. That cell is its impact cell: footprint, explosion and `.onImpact`
  payload follow the normal impact route. Creatures overlapping at that cell are
  each hit once. A neutral creature is not steered toward but does stop the
  shot. Today a shot flies on through a creature and counts a hit on every tick
  its path crosses the body (`CreatureTick.swift`), so without this a homing
  shot could circle its target and hit it every tick.
- Both runs hand the simulation this tick's bodies and targets before it
  advances, beside `ownerBodyCells`; the streamed run restores them if the tick
  throws. They are derived state: not saved, not in the digest. The projectile
  pass stays single-threaded and uses no RNG.
- Released payloads and draw-many shots steer individually by the same rule
  (a released payload keeps its carrier's owner). Creature-owned, world-owned
  and digging shots do not steer.
- Radius and turn divisor are named constants; the values above are first
  values, not playtested. Bump `SaveCodec.rulesVersion` with its pins; the save
  layout and `digestVersion` stay. In-flight shots are never saved.
- Update the creature-hit rule in `docs/interfaces/spells-crafting.md` (homing
  is the exception to "a creature hit is not an impact") and the flag's comment.
- Showcase: a new scenario in which a missile aimed past a creature turns into
  it.

Out of scope: a homing modifier for other spells, homing enemy shots, line of
sight, trails, new effects or sounds (`spell-impact-effects` owns impact
effects), and any change to how non-homing shots hit.

## Acceptance

- [ ] A missile cast through the run's `castSpell`, on a straight path 12 cells
      above the top of a still hostile creature 60 cells away, hits it. The same
      shot without the flag misses.
- [ ] That creature takes shot damage on exactly one tick, and the missile is
      gone after that tick.
- [ ] The same shot with `speed_up` applied hits too.
- [ ] A creature beyond the radius, a dead creature, a neutral unprovoked
      creature and a dormant boss do not change the path.
- [ ] A neutral creature standing in the path is hit once and ends the shot.
- [ ] An engaged boss is steered toward, takes one hit, and ends the shot.
- [ ] Of two creatures at equal distance the lower id is chosen, whatever their
      order in the target list.
- [ ] Steering changes no velocity component by more than the turn step in one
      tick, and none ever exceeds launch speed.
- [ ] A creature-owned shot with `.homing` follows the same path as one without.
- [ ] A homing carrier with an `.onImpact` payload releases it at the creature.
- [ ] A shot that starts inside a creature's body hits it and ends that tick.
- [ ] One test in Cave Run and one in the streamed run show the steering.
- [ ] Two runs with the same seed and inputs give the same digest. A save with a
      missile in flight still succeeds and restores without it.
- [ ] The showcase scenario shows the turn and the hit within its time box.
