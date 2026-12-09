---
id: creature-flask-throwers
title: Creatures throw their carried flask
status: planning
priority: 50
complexity: 6
track: noita
depends: [creature-corpse-loot-carry]
blocked-by: []
areas: [entities, sim-rules]
runner: claude
---

## Why
Carried flasks are now only loot. In Noita-like games, enemies throw potions
that shatter into their liquid, which turns the material simulation into an
enemy weapon and makes carried items matter before death.

## Scope
A species with carriedFlask (healmender today, or a new thrower species) throws
it at the player when in range with line of sight. The flask flies
ballistically, shatters on impact into at most FlaskFill.cells cells of its
material through the paint-command path, and sets carriedFlask to nil, so the
creature drops no flask on death. Showcase: an oil or acid flask thrown at the
player, shattering into a puddle; the MP4 path is part of the QA evidence.

## Acceptance
- A thrower spawned with an acid flask throws it within N ticks of line of
  sight, and acid cells (at most the flask's fill) appear at the impact point.
- After the throw, the creature's death drops no flask; a creature that has not
  thrown still drops exactly one.
- Same seed and inputs replay identically through throw and shatter.

Open before Todo: share one thrown-flask mechanic with the player throw in
levitation-flasks (projectile with a material payload or a separate thrown
entity), decided by the architect; choose the thrower species and its flask
material; set N.
