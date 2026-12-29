---
id: particle-age-across-ticks
title: Particles age and fade across ticks
status: inprogress
priority: 36
complexity: 5
track: noita
depends: [rendering-pipeline-foundation]
blocked-by: []
areas: [rendering]
runner: claude
---

## Why

`ParticlePass` rebuilds its particles from the emitters on every draw and advances them by one
step, so a particle never moves further or fades over later ticks.

## Scope

- Derive particle position and fade from `tick - spawnTick` (deterministic, no per-draw state).
- Emitters that should be visible for more than one tick (creature death blood at least) persist
  for their lifetime in the published frame.

Out of scope: a GPU particle path, new emitter kinds.

## Acceptance

- A headless test renders the same emitter at three successive ticks and finds particles farther
  from the origin and more transparent each time.
- A death-blood emitter is still drawn 3 ticks after the death and gone after its lifetime.
- Drawing the same frame twice gives byte-identical output.
- The scenario or capture evidence shows the burst; `scripts/checks.sh <worktree> --full` passes.

## Result
