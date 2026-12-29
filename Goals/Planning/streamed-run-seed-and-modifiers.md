---
id: streamed-run-seed-and-modifiers
title: Seed entry and run modifiers in the streamed run
status: planning
priority: 26
complexity: 5
track: noita
depends: [world-continuous-descent]
blocked-by: []
areas: [app-host, sim-rules, persistence-core, worldgen, hud]
runner: claude
---

## Why
New Run offers seed entry and run modifiers. The Streamed Run button always picks
a random seed and runs with `.none` modifiers, so the continuous world cannot
replace New Run without losing both (`continuous-world-default-run`).

## Scope
Idea, not yet specified: a streamed run can be started on an entered seed and
with chosen run modifiers, and both are kept by save and load. Which modifiers
mean something in the continuous world is for refinement.

## Acceptance
- New Run's seed entry and run modifiers work for the continuous world: the
  entered seed builds it and each chosen modifier takes effect.
