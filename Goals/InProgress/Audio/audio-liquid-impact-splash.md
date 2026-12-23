---
id: audio-liquid-impact-splash
title: Splash sounds when material falls into liquid
status: inprogress
priority: 27
complexity: 5
track: noita
depends: [audio-material-contact]
blocked-by: []
areas: [audio, sim-engine, sim-rules]
runner: claude
group: audio
---

## Why

PLAN.md pillar 6 (presentation and feel): pouring water or dropping sand into a
pool should be audible. `audio-material-contact` covers reactions only; a splash
is movement, detected elsewhere.

## Scope

- Feed the existing contact aggregation when a falling sand or water cell
  (the velocity-resolved fallers; blood, oil, acid and the rest are out of
  scope) at or above one named speed threshold enters, or lands on, a liquid;
  the pair is (falling material, liquid). The threshold is defined once as a
  named constant, shared with `audio-contact-sand-landing` (which reuses the
  hook and assumes `MaterialVerticalMove.stepCount`); pick the unit, state
  the number in `## Result`.
- Two detection points per schedule: (a) a vertical move that stops with a
  liquid in the next cell (destination plus direction; water moves at most
  3 steps, so the read stays within `PhasedChunkTable.maximumReach`); (b) a
  blocked-fall displacement of a liquid by sand (`sandFallback`/`sandAction`
  writes, which bypass `verticalMove`). The current hook is skipped after a
  vertical move and gated on `isActor` (`Simulation.swift` ~1140-1167,
  `PhasedWorker.swift` ~350-370); neither gate may suppress a splash.
- Detection is read-only: it observes a move the existing code already made
  and never changes where, when or how fast a cell moves. Do not edit
  `MaterialVelocityResolver`, `MaterialVerticalMove`, `MaterialAction` or any
  behavior file in `SimulationCore/Materials`. Take the impact speed from the
  motion read before `resolve` (`motionAt(position)` in `Simulation.swift`,
  `motion(x:y:)` in `PhasedWorker.swift`) or from `stepCount`; the resolver
  zeroes motion on landing, which also stops the next tick from re-emitting.
- Both schedules apply the same detection rule and pass the same scenario
  tests; the phased schedule emits the same events at every worker count.
  Scan and phased are different rule sets with different digests, so the two
  are not required to match each other event for event. Files:
  `MaterialContact.swift`, `Simulation.swift`, `PhasedWorker.swift`.
- One impact emits one event, positioned at the landing cell
  (`verticalMove.destination`, or the displacement destination): no
  duplicate from the two detection points, no displaced-source event.
- Splashes share the 16-event cap. Order: reactions, then splashes, then
  burning (`ranksBefore` in `ContactCandidate.swift` is today a two-way
  reaction/burning switch; add the splash kind as a new group
  `(faller, liquid, bucket)`, not a reaction). `docs/interfaces/materials-reactions.md`
  states this order and the two schedules, with no sentence contradicting it.
- Showcase scenario `liquid-impact-splash` (`SandboxCatalog.all` plus its
  fingerprint file): its test asserts each advertised impact by tick and
  position, not only that some event occurred.
- Flip `testSandFallingIntoWaterEmitsNothing` (`AudioContactDetectionTests.swift`)
  to the new behavior; keep `testSandSwappingDiagonallyAndSidewaysIntoWaterEmitsNothing`
  and `testFlowingWaterEmitsNothing` as negatives.
- `docs/interfaces/host-and-input.md` (contact keys, near line 536-551) says
  sand never emits and names the water key `impact-water`; update it for
  splashes (a doc edit, not a host change).
- After updating from `main`, append the scenario as one line at the end of
  `SandboxCatalog.all`; on a conflict take `main`'s list and re-add the line.
- Update the contract in `docs/interfaces/materials-reactions.md`.

Out of scope: character, creature, rigid-body or debris splashes, new sound
assets, host changes.

## Acceptance

- Water or sand dropped from height into a pool emits a contact event at the
  surface bucket; in the host it resolves to `impact-water` for a water pair.
- A resting pool emits no events over 600 ticks, and liquid levelling or
  flowing sideways without falling emits none.
- A continuous pour emits within the per-tick cap and does not displace a
  reaction event near the character.
- Same seed and commands give the same event sequence; per-tick digests are
  identical with and without a sink; golden digests unchanged: the replay and
  golden digest tests pass without re-recording: `Tests/SimulationCoreTests/GoldenDigests.swift`
  and the existing `Tests/ScenarioFingerprints/*.txt` are unchanged; only the
  new `liquid-impact-splash.txt` is added.
- A falling cell below the velocity threshold, and a fall onto a non-liquid,
  emit none (negative tests named for the intent).
- Release `SimBenchmark` with the audio sink: p95 at most 8 ms and at most
  0.2 ms above the run without it, on every scene.
- `scripts/checks.sh <worktree> --full` passes; the macOS app launches.

## Notes for the next pass

Three earlier passes ended without delivery: the code review returned CHANGES
each time and the last pass hit the 12 h limit. The blocking finding was an
edit to `MaterialVelocityResolver` that can change golden replay digests; the
majors were duplicate or displaced-source scan events, a showcase test that
does not prove its impacts, a phased path gated on actors that skips sand, and
a contract that contradicted the behavior. The Scope above encodes the fix for
each. The old worktree held uncommitted work from those passes: start from
`main`, take only what is read-only detection, and discard resolver changes.
Land the scan schedule first, then the phased schedule, each with its tests,
so a limit hit leaves a delivered half.

## Result

Sand and water that fall into a liquid now emit a splash contact at the landing
cell, pair (falling material, liquid). The host plays `impact-water` for water
and for sand into water. Only the phased schedule exists (scan is retired). The
resolver and the material behavior files are unchanged.

- Threshold: `impactSpeedThresholdQ8` = 512, in Q8 cells per tick (2 cells per
  tick). Minimum drop: 5 empty cells.
- Continuous pour (30-cell fall into a 40-deep pool, 10 s averages): sand 9.0
  splashes/s (1 cell wide) and 7.2/s (3 wide); water 16.4/s and 3.0/s. Never
  more than one per tick in those runs.
- Silent by design: a landing on a surface that is moving, was heated or reacted
  that tick; fast sand leaving diagonally. A frozen chunk counts as a floor.
  Cells that land later on a freshly resting puddle do splash.
- Showcase `liquid-impact-splash`: 4 drops, 7 splash events, 127 ticks.

Benchmark (Release `SimBenchmark` at 8830b8bc6, 5 alternating pairs, process
priority 31). This is the rerun: 1-minute load average 25 at the start and 3-10
afterwards, so not a quiet machine. A first series (load 16 at the start) put
the median difference over 0.2 ms, at 0.25-0.67 ms, on `cave_run_1024x512`,
`cave_run_512x256`, `idle_cave_1024x512` and `idle_cave_512x256`. Median p95 in
ms without and with the sink, then the median paired difference:

| Scene | Without | With | Difference |
|---|---|---|---|
| cave_run | 0.42 | 0.38 | -0.04 |
| cave_run_1024x512 | 2.59 | 2.28 | -0.34 |
| cave_run_512x256 | 1.21 | 1.01 | -0.18 |
| idle_cave | 0.31 | 0.35 | -0.02 |
| idle_cave_1024x512 | 2.63 | 2.12 | -0.52 |
| idle_cave_512x256 | 1.18 | 1.03 | -0.12 |
| sand_avalanche | 8.71 | 8.82 | -0.02 |
| water_oil_pool | 149.27 | 151.23 | -2.74 |
| fire_oil_burn | 173.54 | 189.94 | -0.17 |

- The 8 ms limit is missed on `sand_avalanche`, `water_oil_pool` and
  `fire_oil_burn`, with and without the sink. `main`'s figures were not
  obtained (the build was denied by the pass's permissions), so whether `main`
  misses it too is not shown.
- Single pairs on the heavy scenes swing by tens of milliseconds, so they cannot
  resolve a 0.2 ms difference.

Unverified: sound by ear (including whether this splash rate sounds right),
physical iPhone, `main`'s benchmark figures.
