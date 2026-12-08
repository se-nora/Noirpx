---
id: world-streaming-creatures
title: Creature spawns in streamed chunks
status: planning
priority: 46
complexity: 8
track: noita
depends: [world-streaming-host-integration, world-streaming-biome-content]
blocked-by: []
areas: [creature-ai, entities]
runner: claude
---

## Why
The streamed run has no creatures: nothing lives in its caves. Creatures
should appear as chunks stream in and leave as they stream out, so the large
world has company and danger, within the streamed world's acting-cell budget.

## Scope
Spawn creatures deterministically per streamed chunk from the seed and the
biome (using `world-streaming-biome-content`'s biomes and the existing
creature roster and spawn ecology), tied to chunk residency: spawn on install,
despawn or freeze on eviction, and decide what a creature's state does when
its chunk is evicted and returns. Creature simulation must respect the
residency gate (entities read non-resident space as empty and writes there are
dropped). Out of scope: new species, persistence of creature state, and
anything that changes the generator's constants.

## Acceptance
- A seed and start spawn the same creatures in the same chunks on every run;
  a replay test with a golden covers it.
- Creatures exist only in resident chunks; none is simulated outside
  `simulatedRadius`.
- The acting-cell budget test and `SimBenchmark --streaming` stay within
  their limits with creatures present.
- A screenshot of a streamed-run cave with a creature on screen, recorded with
  `goalq.py visual`.
