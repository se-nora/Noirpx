---
id: streamed-creature-habitat-gaps
title: Give the streamed world's absent creature kinds somewhere to spawn
status: planning
priority: 40
complexity: 5
track: noita
depends: [streamed-creature-spawn-plan]
blocked-by: []
areas: [creature-ai, worldgen, streaming]
runner: claude
---

## Why
The streamed spawn plan places a rolled kind only where generated terrain
satisfies its spawn rules, with no substitution. Slimeskimmer can never spawn,
nor can crystalstalker in band 7, and in bands 1, 6 and 7 the measured density
is below half the roster target (see "Creatures" in
`docs/interfaces/world-streaming.md`). Serves PLAN.md pillar 3 (Hostile caves).

## Scope
- Choose per gap between: a re-roll among the kinds that have a site when the
  rolled kind has none (the smallest fix for low density, terrain unchanged),
  a streamed-only spawn rule, or a terrain change (habitat in the band
  pockets).
- A terrain change is a visible worldgen change: it needs a showcase scenario
  and may need re-recorded fingerprints. Changed spawn rules add `entities` to
  `areas`.
- Non-goals: Cave Run spawn planning and its digests, new creature kinds.

## Acceptance
- For each band the measured spawn density is at least half the roster target
  over a stated sample, and a test fails when it drops below a stated floor.
- Every rostered kind spawns in at least one of its bands. Leaving a kind with
  no spawn anywhere in the streamed world needs an owner decision; without one
  the goal ends blocked.
- The spawn plan's safety and determinism tests pass; changed pinned lists and
  goldens are listed.
