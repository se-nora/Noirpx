---
id: world-streaming-creatures
title: Creatures in the streamed world
status: inprogress
priority: 5
complexity: 2
track: noita
depends: [streamed-creature-spawn-plan, streamed-creature-simulation]
blocked-by: []
areas: [creature-ai, entities, streaming]
group: world-streaming-creatures
runner: claude
---

## Why
The streamed world is empty of life: the app publishes no creatures for a
streamed run, and creature spawning and stepping exist only for a whole
`CaveWorld` inside `CaveRun`. A world that loads and unloads by chunk needs
spawns that are a function of position and a rule for what happens to a
creature when its chunk leaves. PLAN.md names creatures as a gap of the
streamed run. Serves PLAN.md pillar 3 (Hostile caves).

## Scope
Parent of two sub-goals; this file is the closing check, not an
implementation pass.

- `streamed-creature-spawn-plan`: a pure per-chunk spawn function from seed,
  chunk and the biome band's roster.
- `streamed-creature-simulation`: creatures live, act and are published in a
  streamed run, tied to chunk residency.
- Non-goals: new creature kinds, nests and spawners
  (`creature-spawner-nests-*`), creature persistence in saves, Cave Run
  creature behaviour.

## Acceptance
- Both sub-goals are merged.
- PLAN.md's streamed-world state and `docs/interfaces/world-streaming.md` no
  longer list creatures as missing from the streamed run.
- `swift test -c release`, `scripts/replay-gate.sh` and
  `SimBenchmark --streaming` pass.
- Showcase scenario: covered by `streamed-creature-simulation`; this closing
  pass adds none.
