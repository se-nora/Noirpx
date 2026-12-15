---
id: streamed-creature-shot-damage-tests
title: Test creature shots and every creature damage cause in the streamed run
status: planning
priority: 46
complexity: 3
track: noita
depends: [streamed-creature-simulation]
blocked-by: []
areas: [creature-ai, streaming]
group: world-streaming-creatures
runner: claude
---

## Why
No kind in the streamed spawn roster shoots, so shot damage reaching the
streamed character is untested, and the save codec round trip covers only the
contact cause. Serves PLAN.md pillar 3 (Hostile caves).

## Scope
- Tests only, with a ranged species added through the test seam.
- Non-goals: adding ranged kinds to the streamed roster.

## Acceptance
- A test adds a ranged creature to a streamed run and health drops with cause
  `.creatureProjectile`.
- Codec round trips pass for runs whose last cause is `.creatureProjectile` and
  `.explosion`.
- A negative test pins that an explosion from a creature projectile deals no
  blast damage to the streamed character.
