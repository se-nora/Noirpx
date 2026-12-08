---
id: world-streaming-modified-chunk-persistence
title: Save and resume a streamed world
status: planning
priority: 30
complexity: 6
track: noita
depends: [world-streaming]
blocked-by: []
areas: [sim-engine]
runner: claude
---

## Why
A streamed world keeps externally modified chunks in an in-memory
`ModifiedChunkStore`, and a residency-gated `Simulation` rejects saving and
loading, so a streamed run cannot be resumed. Coordinate with `run-save-resume`.

## Scope
Save the store and the resident modified chunks together with the seed, tick,
random state, focus, install budget and a generator terrain version, in a
versioned, bounded encoding with atomic writes; restore by recentering and
installing from the saved store. Lift the rejection of save and load on gated
simulations once the format exists. A bound on the store's size (or spilling
it to disk) belongs here too.

## Acceptance
- Save, quit and resume a streamed world: every modified chunk, the tick and
  the random state match, and the next ticks replay to the same digest as an
  uninterrupted run.
- A save from another generator terrain version is rejected explicitly.
- Corrupt or truncated saves are rejected without partial state.
- In the app, Save & Quit in a streamed run followed by load restores the same run (host test).
