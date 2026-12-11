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

Written at delivery.
