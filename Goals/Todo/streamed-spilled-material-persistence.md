---
id: streamed-spilled-material-persistence
title: Spilled material survives chunk eviction
status: todo
priority: 30
complexity: 5
runner: claude
track: noita
depends: []
blocked-by: []
areas: [sim-engine, streaming]
refinement-costs: 6.74
refinement-costs-architect: 2.30
refinement-costs-manager: 3.89
refinement-costs-po: 0.55
---
## Why
Terrain the player changed must persist in the continuous world (PLAN.md
pillar 1, living material world). The streamed world keeps an evicted chunk
only when a writer outside the material pass changed it, so liquid or powder
that flows from there into an untouched chunk is lost or copied:

- painted sand or water that falls into a neighbouring chunk is gone when the
  player returns;
- a dig that drains a generated pocket in a neighbouring chunk duplicates it:
  the dug chunk keeps the liquid and the source regenerates full;
- a save and load restores such a chunk's content without the flag, so the
  next eviction drops it.

The cases are reachable in the app's streamed run through spells, brush paint
and erase, and painted blasts. This is established from code reading and
`docs/interfaces/world-streaming.md` "Modified chunks", not yet by a run.

## Scope
- First add the failing tests for the cases above. If they pass on main,
  nothing is lost: end the goal with them as evidence.
- Spread the persistence flag with flow: when the material pass moves a liquid
  or powder across a chunk edge and either chunk was flagged when the pass
  began, both are flagged. Heat-only changes and gas crossing an edge do not
  spread it, and neither does a reaction or fire that moves no liquid or powder
  across. Streamed world only; Cave Run behaves as before.
- Results stay independent of the worker count and unit order.
- The flag no longer means only "externally written": rename the identifiers
  and comments to match (`externallyWritten`, `externallyModified` and their
  users), and state in "Modified chunks" and in the store decision in `PLAN.md`
  what persists and what still reverts.
- Files: `Session/PhasedWorker.swift`, `Session/Simulation.swift`,
  `Session/StreamedResidency.swift`, `World/ModifiedChunkStore.swift` under
  `Sources/SimulationCore/`, with their tests.
- `testMaterialPassWritesDoNotFlagChunksOnTwoWorkers` pins the old rule;
  update it to the new one.
- Non-goals: keeping generated pockets that settle away from any player change
  (the world may become inconsistent), a larger store or a different
  forgetting order, a save-format change, and repairing spills in saves made
  before this change.

## Acceptance
- Painted sand and painted water that cross at least two chunk edges, one of
  them sideways, are cell-identical at reinstall after the chunks involved are
  evicted and return. Fails on main.
- After a dig drains a generated pocket across a chunk edge and it settles,
  eviction and return do not refill it: the liquid cell count over all chunks
  involved is the same before eviction and at reinstall (a liquid that does
  not react). Fails on main.
- The first case also holds with a save and load between the spill and the
  eviction. Fails on main.
- Gas-only and heat-only changes across a chunk edge do not flag the
  neighbour; `testDoesNotPersistSettleOnlyChunks` passes unmodified.
- Flagged and stored chunk sets are equal on every tick for 1, 2 and 4
  workers.
- In a fixed scene, from a stated tick the flagged count stays constant for
  120 ticks and covers only chunks the material reached.
- A full-depth dig three chunks wide that also lets generated sand and liquid
  flow into its side chunks ends with `revertedModifiedChunks == 0`, and
  `StreamedWorldHeavyDigTests` passes unmodified. The Result reports the peak
  flagged plus stored chunks against the 2,048 bound. If the rule cannot meet
  this, do not deliver it as is: report the numbers, since earlier digging
  would be forgotten.
- `SimBenchmark --streaming` and `--streaming-priority`, three runs each before
  and after on the same Mac: tick p95 stays under 8 ms and the median p99
  after is not above the highest p99 before. Not iPhone evidence.
- The save format and its version are unchanged; scenario fingerprints and
  replay goldens pass, or are re-recorded with the reason for each.
- Showcase: the Result states why no scenario fits (the proof needs walking
  past the keep distance and back, mostly idle footage).

## Result
