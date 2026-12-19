---
id: sim-retire-scan-schedule
title: Remove the scan schedule, leaving phased as the only material pass
status: inprogress
priority: 16
complexity: 8
track: perf
depends: [sim-streamed-phased-schedule]
blocked-by: []
areas: [sim-engine, tests-infra]
runner: claude
---

## Why

The simulation core has two material-pass implementations, scan and phased,
with duplicated write helpers (set, motion, thermal rules). Their digests differ
by design (keyed draws, tile order), so neither checks the other, and every rule
change is written and verified twice. Owner decision: scan is removed, as a hard
cutover. On iPhone 16 Pro phased is 1.52x to 3.7x faster (PLAN.md table).

## Scope

- Delete `SimulationSchedule.scan`, the scan loop in `Simulation.advance`, its
  helpers and `ResidentSimulation`.
- Move the tests that name `.scan` to phased and re-record all golden digests
  with `scripts/regenerate-golden-digests.sh`.
- Re-record the scenario fingerprints in `Tests/ScenarioFingerprints` where
  they move.
- Bump `SaveCodec.rulesVersion`; saves made under scan no longer replay.
- PLAN.md, README and INTERFACES.md describe one schedule.

## Acceptance

- `scripts/replay-gate.sh`, `scripts/phased-replay-gate.sh` and
  `scripts/checks.sh` are green.
- A full grep for `.scan`, `SimulationSchedule.scan` and scan-only branches
  shows no reference to the scan path outside change records.

## Result
