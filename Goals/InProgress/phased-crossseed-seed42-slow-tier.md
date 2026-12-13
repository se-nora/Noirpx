---
id: phased-crossseed-seed42-slow-tier
title: Cover CrossSeed seed 42 at 256x128 under phased workers 1, 2 and 4
status: inprogress
priority: 60
track: test
depends: [slow-tier-failures]
blocked-by: []
areas: [tests-infra]
complexity: 2
---

## Why

`testPhasedReplayCrossSeed_256x128`
(`Tests/SimulationCoreTests/CaveRunTests.swift`) replays seed 1 only through
`assertPhasedReplayAgrees`, which compares the trace under 1, 2 and 4 workers
and pins it in `GoldenDigests.phasedTable`. Its comment says a second seed
would exceed the 3 s default-tier limit and that
`PhasedScheduleTests.testOneAndFourWorkersAgreeEveryTickOnScriptedCaveRun`
covers seed 42. That test runs 150 ticks with workers 1 and 4 and pins
nothing, so seed 42 at 256x128 has no 2-worker run and no pinned trace. The
128x64 quick test already replays seeds 1 and 42.

## Scope

- Measure the Release time of the 256x128 replay for seeds 1 and 42 together.
  Seed 1 alone takes about 0.7 s unloaded.
- If both seeds fit the 3 s default-tier limit: `testPhasedReplayCrossSeed_256x128`
  replays seed 1 then seed 42 in one test, as `testPhasedReplayQuick_128x64`
  does, and its one `phasedTable` value is re-pinned with
  `scripts/regenerate-golden-digests.sh`. Test count, trace-line count and
  table size stay as they are.
- If they do not fit: seed 42 gets its own slow-tier test. Its name must not
  match the `/testPhasedReplay` filter of `scripts/phased-replay-gate.sh`,
  because that gate requires an exact count of passed tests and zero skipped;
  or the gate, `scripts/regenerate-golden-digests.sh` (which requires exactly
  8 `phasedTable` lines) and the table are updated together so all counts
  agree.
- The comment on the test states what covers seed 42.
- Files: `Tests/SimulationCoreTests/CaveRunTests.swift`,
  `Tests/SimulationCoreTests/GoldenDigests.swift`, and in the second case
  `scripts/phased-replay-gate.sh` and `scripts/regenerate-golden-digests.sh`.

Depends on `slow-tier-failures` because it moves golden digests in the same
table.

Non-goals: engine changes; other seeds or sizes; the unpinned
`PhasedScheduleTests` test.

Showcase: exempt (tests only).

## Acceptance

- A test replays seed 42 at 256x128 under 1, 2 and 4 workers, requires equal
  traces and compares against a pinned golden value; changing the pinned value
  locally makes it fail (not committed).
- `sh scripts/phased-replay-gate.sh` and `sh scripts/replay-gate.sh` pass.
- `sh scripts/regenerate-golden-digests.sh` leaves
  `Tests/SimulationCoreTests/GoldenDigests.swift` byte-identical when run on
  the delivered tree.
- No default-tier test exceeds 3 s in Release in
  `.build/noirpx-test-timings.tsv`; `## Result` gives the measured time of the
  changed or added test.

## Result

Written at delivery.
