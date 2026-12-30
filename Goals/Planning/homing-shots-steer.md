---
id: homing-shots-steer
title: Make homing shots turn toward enemies
status: planning
priority: 38
track: noita
depends: []
blocked-by: []
areas: [spells, sim-rules, streaming]
runner: claude
---

## Why

The shipped spell `magic_missile` carries the `homing` flag
(`RecipeRegistry.swift`), but no code reads it, so it flies straight. Shots that
seek their target are a core wand behaviour in the genre.

## Scope

- A player-owned shot with `.homing` turns toward the nearest living enemy
  within 48 cells (Chebyshev distance) of the shot. Enemies are creatures that
  are hostile to the player or provoked, and the living boss. Neutral creatures
  are ignored.
- Ties: lowest creature id first; a creature before the boss.
- Turn limit: each velocity component moves toward the wanted value by at most
  128 (Q8) per tick. Integer arithmetic only. No component exceeds the shot's
  speed because of steering.
- The target is chosen again every tick. With no target the shot keeps its
  velocity.
- No line of sight: terrain stops the shot as it does today.
- A homing shot is spent on the first creature or boss it hits, and ends as it
  would on a terrain hit at that cell (explosion and payload release included).
  Today a shot flies on through a creature and counts a hit on every tick its
  path crosses the body (`CreatureTick.swift`), so without this a homing shot
  could circle its target and hit it every tick.
- Creature-owned and world-owned shots with the flag fly straight. No shipped
  creature spell homes.
- Both runs supply targets before the simulation advances. Targets are derived
  each tick and are not saved.
- Radius and turn step are named constants; the values above are first values,
  not playtested. Bump `SaveCodec.rulesVersion`.
- Showcase: a new scenario in which a missile aimed past a creature turns into
  it.

Out of scope: a homing modifier for other spells, homing enemy shots, line of
sight, trails, new effects or sounds (`spell-impact-effects` owns impact
effects and excludes homing), and any change to how non-homing shots hit.

## Acceptance

- [ ] A missile aimed so that its straight path passes 12 cells above a still
      hostile creature 60 cells away damages it. The same shot with the flag
      removed misses.
- [ ] That creature takes the damage of exactly one hit, and the missile is
      gone after it.
- [ ] A creature beyond the radius, a dead creature and a neutral, unprovoked
      creature do not change the path.
- [ ] Of two creatures at equal distance, the lower id is chosen, whatever their
      order in the target list.
- [ ] In one tick no velocity component changes by more than the turn step
      from steering.
- [ ] A creature-owned shot with `.homing` follows the same path as one without.
- [ ] A test in each run (Cave Run and streamed run) shows the missile steering.
- [ ] Two runs with the same seed and inputs give the same digest; save and load
      with a missile in flight continues as the existing projectile save rules
      allow.
- [ ] The showcase scenario shows the turn and hit within its time box.
