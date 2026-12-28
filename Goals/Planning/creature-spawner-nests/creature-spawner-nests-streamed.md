---
id: creature-spawner-nests-streamed
runner: claude
title: Spawner nests in the streamed world
status: planning
priority: 43
track: noita
depends: [creature-spawner-nests-integration]
blocked-by: []
areas: [entities, world-gen]
group: creature-spawner-nests
---

## Why
The nest integration goal covers Cave Run only. If the continuous world becomes the default run, spawner nests disappear from play.

## Scope
- Deterministic nest placement per chunk or band of the streamed world, next to the streamed creature spawning.
- Out of scope: new nest kinds, changes to Cave Run placement.

## Acceptance
- The same seed gives the same nests regardless of the order in which regions become resident.
- A destroyed nest stays destroyed after its region is evicted and loaded again.

## Result
