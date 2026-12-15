---
id: streamed-creature-simulation
title: Simulate and show creatures in the streamed run
status: inprogress
priority: 18
complexity: 8
track: noita
depends: [streamed-creature-spawn-plan, streamed-run-vitals-core, streamed-showcase-capture]
blocked-by: []
areas: [creature-ai, entities, streaming, host, simulation-worker]
group: world-streaming-creatures
runner: claude
---

## Why
With a per-chunk spawn plan and player health in place, the streamed run still
has no creatures: creature stepping (`advanceCreatures` and its helpers) lives
inside `CaveRun` and assumes a whole world, and the streamed bundle publishes
an empty creature list. Creatures in a streamed world also need a lifecycle
tied to chunk residency so their count and cost stay bounded. Serves PLAN.md
pillar 3 (Hostile caves).

## Scope
- `Sources/SimulationCore/Session`: creature stepping moves out of
  `CaveRun.swift` into a shared type that works on a cell reader and writer,
  the character and a creature list. `CaveRun` calls it; its behaviour and
  digests do not change.
- `Sources/SimulationCore/Session/StreamedRun.swift`: when a chunk enters the
  simulated region its planned spawns become creatures; creatures step only
  inside the simulated region; contact and attack damage reach the player
  through the shared vitals rules, and player damage can kill a creature.
- Lifecycle rule: a creature whose chunk leaves the simulated region is
  removed. When the chunk returns, its planned spawns appear again, except
  spawns recorded as killed in this run. The killed record is a set of spawn
  identities (chunk and index), bounded by a stated cap, and is part of the
  state digest.
- Live creatures have a stated cap; their acting cells count against
  `StreamedWorld.maxActingCellsInSimulatedRegion` where they create acting
  material.
- `AppleHost/SnapshotBundle.swift` (`from(streamed:)`) publishes the creatures;
  the renderer and HUD draw them as in a Cave Run.
- Docs: `docs/interfaces/world-streaming.md` ("Creatures") and PLAN.md.
- Non-goals: creatures that follow the player across unloaded chunks,
  creature state that survives eviction (position, health), creatures in
  saves, nests and spawners, new creature kinds or behaviours.

Assumption: removal on eviction with reappearance from the seed is the
lifecycle; a creature that wandered into another chunk belongs to the chunk it
stands in when that chunk leaves. A killed spawn stays dead for the run.

## Acceptance
- All existing `CaveRun` golden digests and `scripts/replay-gate.sh` pass
  unchanged.
- Tests: a chunk entering the simulated region yields exactly its planned
  spawns; no creature exists or steps outside the simulated region after any
  tick of a scripted traverse; leaving and returning restores the planned
  spawns without duplicates; a killed spawn does not return; live creatures
  and the killed record never exceed their caps.
- A test shows a creature attack lowers player health with a creature cause,
  and a player attack removes a creature.
- `StreamedRunReplayTests` pins a new golden with creatures; two runs with one
  seed, start and inputs match.
- `SimBenchmark --streaming` and `--streaming-priority` pass their tick,
  residency and acting-cell limits with creatures on; tick p95 and p99 before
  and after are quoted, labelled local Mac only.
- A host test gets a non-empty creature list in the bundle of a streamed run
  near a planned spawn.
- Showcase: one streamed scenario under `Sources/SandboxScenarios/Scenarios/`
  shows the player meeting a creature and one of the two taking damage; a test
  asserts the encounter happens inside its `durationTicks`; the MP4 rendered
  with `CaptureComparison --scenario <id> --out .goal/showcase/<id>.mp4` is in
  the QA evidence by absolute path.

## Result

The streamed run now simulates and draws creatures. Planned spawns become
creatures when their chunk enters the simulated region, leave with it, and
killed spawns stay dead for the run (capped record). Creatures hurt the
character through the shared vitals rules and can be killed. Creature stepping
is shared with the Cave Run, whose digests are unchanged.

New showcase scenario `streamed-creature-encounter`. Re-recorded fingerprints:
`guide-corridor-descent`, `streamed-band-boundary`, `streamed-fall-death`,
`streamed-lava-band`.

`SimBenchmark`, local Mac only, one run each, tick p95/p99 in microseconds
before and after: `--streaming` 366/394 and 555/746; `--streaming-priority`
with pre-generation 266/542 and 173/217, without it 1199/2056 and 619/723.
All runs passed their limits. Machine load differed between runs, so these show
neither a speedup nor a slowdown.

Limits for the player:

- The app shows no health loss yet, and a creature can leave the character
  frozen with no death screen (`streamed-run-vitals-host`).
- A creature can appear inside the view at the edge of the simulated region.
- Kills and creature state are not saved. A save is refused for the one tick a
  creature blast is queued.

Unverified:

- iPhone performance and touch.
- Cost near the 162 live-creature cap (benchmarks reached 7).
- Creature movement in the running app (one still capture, judged by eye).
- Frames of the final encounter video (an earlier render shows the bite).
- Creature shot damage in the streamed run, and codec round trips for causes
  other than contact.
