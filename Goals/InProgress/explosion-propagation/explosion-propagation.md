---
id: explosion-propagation
title: Explosions that read as shockwaves (round, shadowed, felt)
status: inprogress
priority: 18
complexity: 3
track: noita
depends: [explosion-blast-shape, explosion-damage-events, explosion-camera-shake, explosion-cap-claims, explosion-power-tuning]
blocked-by: []
areas: [sim-engine, sim-rules, entities, rendering]
group: explosion-propagation
runner: claude
---

## Why

Explosions are the main world-shaping tool of the genre (PLAN.md pillar 1). The basics exist: queued explosions with chain reactions, blast flash, debris particles, rigid-body impulses, an audio event and creature and player damage (merged as `explosions`, `projectile-entities`, `explosion-impact-feedback`, `particles-debris`, `explosion-bugfix`). Three things still make a blast read as a rule-table edit instead of a shockwave: the crater is a square with no falloff and ignores walls, only the last explosion of a tick deals damage, and the camera does not react although the trauma consumer exists. Each gap is its own sub-goal; this parent closes the group.

## Scope

Parent of three sub-goals in `Goals/Todo/explosion-propagation/`:

1. `explosion-blast-shape`: round blast with distance falloff, wall shadowing and a crumbled rim.
2. `explosion-damage-events`: every explosion of a tick damages creatures and the player.
3. `explosion-camera-shake`: the render frame carries an explosion camera event.

The parent itself, after the three merge:
- One showcase scenario that shows all three in a single time box: a blast next to a wall (shadow visible), a chained second blast in the same tick window, a creature in range, and visible camera shake.
- The PLAN.md gap table and pillar text describe explosions as they are.

Non-goals for the whole group: new debris kinds (gold nuggets, flask debris), knockback (owned by `health-damage-system`), heat pulses beyond the existing fire and steam conversion, environmental explosion sources (the `world-dynamic-events` group), audio changes, a per-tick breadth-first pressure solver.

## Acceptance

- [ ] The three sub-goals are in `Goals/Merged/`.
- [ ] The combined scenario is in `SandboxCatalog.all`, its test asserts within the time box: cells behind the wall survive, both explosions damage the creature, and the frame of the blast tick carries an explosion camera event.
- [ ] The MP4 from `.build/release/CaptureComparison --scenario <id> --out .goal/showcase/<id>.mp4` is named with its absolute path in the QA evidence.
- [ ] PLAN.md no longer lists explosions as missing.

## Result
