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
