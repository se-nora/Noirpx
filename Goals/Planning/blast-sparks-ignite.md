---
id: blast-sparks-ignite
title: Blast sparks are simulated and can ignite
status: planning
priority: 37
complexity: 7
track: noita
depends: [particle-purpose-cleanup]
blocked-by: []
areas: [sim-rules, persistence-core, rendering]
runner: claude
---

## Why

Owner rule (2026-12-29): particles are welcome, but each one must have a purpose and an effect in the world.
Blast-flash sparks exist only on screen. Serves PLAN.md pillars 1 and 6.

## Scope

- A blast throws a bounded number of sparks as simulation state with a short lifetime, drawn at
  their real cells.
- A spark that reaches a flammable cell (a material with a `combustion` row) has a seeded chance to
  ignite it, then dies. It also dies on any other solid, powder or liquid cell and at the end of its
  lifetime. It never places or removes matter.
- Sparks are not debris: debris is conserved matter that lives until it rests and carries no heat.
  Record in PLAN.md why sparks get their own state and which flight code they share.
- Rolls use a salted hash like `blastRoll`, so the seeded `nextRandom()` stream does not move.
- Live sparks are part of the run digests and of both run save formats, with the version bumps that
  needs.
- Remove the draw-only blast-flash emitter. The flash overlay and the blast's light stay:
  `computeLightSources` derives that light from the emitter today, so derive it from `blastFlash`
  with the same position, colour, radius and intensity.
- Refinement decides: the ignition chance, spark count, speed and lifetime, the caps, whether a
  spark sets off gunpowder (it has no `combustion` row), and what happens in frozen chunks.
- Out of scope: electric sparks and arcs (material-electricity), spell-impact lights
  (projectile-impact-light-publication).

## Acceptance

- Over a fixed set of seeds, the share of sparks that ignite the flammable cell they hit matches the
  chance fixed by refinement within a stated tolerance.
- A flammable cell behind a solid wall is never ignited by a spark.
- A flammable cell beyond the reach of the blast's own neighbour heating ignites with sparks on and
  stays unlit in the same seed with the spark count set to 0.
- Same-seed replay is identical, and a run saved and restored with sparks in flight ends in the same
  state as the uninterrupted run.
- Per-blast and global caps hold under chained explosions; the benchmark stays within the budget
  fixed by refinement.
- A frame with an active flash has no `.explosion` emitter from it and the same light sources as
  before.
- Showcase: an explosion near wood or oil where a spark starts a fire outside the blast radius; its
  MP4 path is part of the QA evidence.

## Result
