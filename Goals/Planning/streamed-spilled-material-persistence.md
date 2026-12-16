---
id: streamed-spilled-material-persistence
title: Spilled material survives chunk eviction
status: planning
priority: 30
complexity: 5
runner: claude
track: noita
depends: []
blocked-by: []
areas: [sim-engine, streaming]
---

## Why
Terrain the player changed must persist in the continuous world. Chunks changed only by the material pass appear not to be stored, so spilled liquid or powder may vanish when its chunk is evicted. Not yet observed.

## Scope
First reproduce the loss with a test that evicts and reloads a chunk changed only by material flow; drop the goal if it does not happen. Then store those chunks within the existing memory limits.

## Acceptance
- A test shows spilled material still in place after its chunk is evicted and loaded again, or the goal is dropped with that test as evidence that nothing is lost.
