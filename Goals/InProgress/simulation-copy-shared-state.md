---
id: simulation-copy-shared-state
title: A copied run does not share simulation state with its original
status: inprogress
priority: 30
complexity: 6
track: noita
depends: []
blocked-by: []
areas: [sim-engine]
runner: claude
---

## Why

PLAN.md requires a deterministic, single-owner simulation core. While testing audio events, copying a `CaveRun` (`var b = a`)
and applying the same `pourFluid` and `advance` to both made their snapshot
digests diverge one tick later; the reproduction ran without audio attached.
`Simulation` is a struct (`Sources/SimulationCore/Session/Simulation.swift:9`)
whose copies share reference-typed storage:

- `SimulationChunk` (line 13) is a final class holding each chunk's cells,
  thermal state, velocities, dirty rectangle and moved stamps. A copy shares
  the chunk table until one side writes, but not the chunks' contents (the
  `ChunkTable` comment at line 153 says so, and
  `Tests/SimulationCoreTests/SimulationChunkTableCopyTests.swift` states it does
  not cover contents). Two copies that both advance mutate the same chunk
  objects, so this is the primary suspect.
- `previousSnapshotCache` (line 206, `private let`) is one `SnapshotCache` shared
  by every copy; copies publish into and read from the same cached chunks.
- `phasedScratch` is already replaced when shared
  (`phasedScratchForAdvance`, line 2704), so it is not a cause.
- `audioPlayback` is a shared reference by design.

The reproduction has not been tried on an older base.

## Scope

- Add a reproduction first, in `Tests/SimulationCoreTests/`, with the shared
  member that changes the result named in the Result. The test copies a
  `CaveRun` and a bare `Simulation`, drives both with the same inputs, and also
  drives only the original and checks the copy's snapshot digest is unchanged.
- Make copies independent: chunk contents and the snapshot cache are owned per
  value (copy on first write by `isKnownUniquelyReferenced` per chunk, as the
  chunk table already does, or an explicit deep copy at the copy point), or make
  implicit copying a compile error where it is not meant (a documented
  `Simulation` copy API). The architect picks one; the tick hot path may not
  slow down (`SimBenchmark` P50 is not worse than `main` on any scene) and no
  scan or phased-1 allocation line may rise.
- Update the `Simulation` doc comments and `docs/` text that describe copy
  semantics.
- Non-goals: simulation rules, replay goldens, the audio sink.

## Acceptance

- A test copies a run, drives both with the same inputs and gets identical
  digests every tick, and a second test shows that advancing one copy leaves the
  other's snapshot unchanged; both fail on `main` or, if the divergence cannot
  be reproduced there, the Result says which member was shared and why no
  observable difference arises.
- `scripts/replay-gate.sh` and `scripts/phased-replay-gate.sh` pass with no
  golden re-recorded; `SimBenchmark --digest` matches `main`.
- `SimBenchmark --phased` P50 tick is not worse than `main` on any scene (local
  Release numbers, recorded in the Result).

## Result

Written at delivery.
