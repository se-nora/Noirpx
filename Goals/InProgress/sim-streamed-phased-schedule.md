---
id: sim-streamed-phased-schedule
title: The streamed world runs on the phased schedule
status: inprogress
priority: 13
complexity: 6
track: perf
depends: [host-phased-schedule]
blocked-by: []
areas: [sim-engine, tests-infra]
runner: claude
---

## Why

`StreamedWorld` hardcodes the scan schedule
(`Sources/SimulationCore/Session/Simulation.swift`, `StreamedWorld.swift`), and
`host-phased-schedule` moves only the Cave Run host. The big world is the end
goal and phased is to be the only material pass, so the streamed run moves
before more streamed tests and goldens are written.

## Scope

- `StreamedWorld` and `StreamedRun` simulate their resident window on the
  phased schedule, with results identical for every worker count.
- Re-record the streamed replay goldens.
- PLAN.md and `docs/interfaces/world-streaming.md` name the schedule.

Non-goals: removing scan (`sim-retire-scan-schedule`), new streamed content.

## Acceptance

- Streamed replay tests show equal digests for 1, 2 and 4 workers.
- `SimBenchmark --streaming` is measured before and after in one session and the
  tick p95 does not regress.
- `scripts/checks.sh` is green.

## Result

The streamed world's material pass runs on the phased schedule. `StreamedWorld`
and `StreamedRun` take `workers:` (default 1, outside 1...64 throws), the app
host passes its phased worker count, and the streaming benchmarks run at that
count. Results are equal for 1, 2 and 4 workers. Three streamed replay goldens
are re-recorded; the phased table is unchanged.

`SimBenchmark` on a loaded Mac, median tick p95 of 5 alternating pairs:
`--streaming` 477 us before, 390 us after; `--streaming-priority` 693 us before,
629 us after.

Changed test expectations: `testDifferentSeedOrInputDiffers` compares the pad
chunk's sand count mid-run and the store instead of the final digest (with keyed
draws the stroke no longer reaches the chunks resident at the end), and the
`PhasedScheduleTests` thread-ID upper bound is 16 instead of 4 (the count unions
the threads of all four phases).

No new showcase scenario: the material rules are unchanged. The streamed
scenario `guide-corridor-descent` covers the change; its fingerprint moves from
`ca176fb5689eda06` to `c0c8a91f2fcfc7fb` with the update order, and its tests
pass unchanged.

The slow tier runs in the merge gate (`checks.sh --full`), not in the pass.

Unverified:
- Visual check: on the delivered code the Release app showed painted sand lying
  on a sloped chamber wall and walking changing `position.x` (8143 to 8156), but
  no sand in flight. An earlier build of this branch, before its rebase onto
  `main`, showed sand falling down a shaft and a pile at rest on a floor, not as
  one batch.
- One `--streaming-priority` run after the change had a single 31 ms tick; cause
  unknown.
- No physical-iPhone timing. The headless-app Streamed Run row in PLAN.md is
  still the scan measurement.
- The `guide-corridor-descent` video was rendered but its frames were not viewed
  (frame extraction was not permitted in the pass).

Left over:
- The 256 acting-cell budget is derived on scan; the phased `--streaming` peak is
  248 (225 before). Follow-up: `streamed-acting-budget-phased`.
  `persistent-lava-budget-and-balance` still quotes the 225 peak.
- Three doc comments in `AppleHost/SimulationWorker.swift`
  (`hostPhasedWorkerCount`, `init(phasedWorkerCount:)`,
  `CaveRunSession.phasedWorkerCount`) name only the Cave Run; they now apply to
  streamed runs too. For `world-streaming-host-priority-residency`, which edits
  that file.
