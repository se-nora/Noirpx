---
id: sim-retire-scan-schedule
title: Decide whether the scan schedule stays as a reference or retires
status: planning
priority: 45
complexity: 8
track: perf
depends: [host-phased-schedule]
blocked-by: []
areas: [sim-engine, tests-infra]
runner: claude
---

## Why
The simulation core has two material-pass implementations, scan and phased, with duplicated write helpers (set, motion, thermal rules). Their digests differ by design (keyed draws, tile order), so no test can compare one against the other, and a rule change made on one path can drift from the other unnoticed. PLAN.md (`:534-545`) records scan as the default serial reference, so removing it reverses a recorded policy and changes every golden digest. That is a project-owner decision.

## Blocked: decision needed from Nora
STATUS: BLOCKED. Exact question:

**Does the scan schedule retire, leaving phased as the only material pass, or does it stay as the serial reference behind a structural guard?**

Facts for the decision:
- Scan cannot cross-check phased: the digests are equal across phased worker counts but differ from scan, so "reference" today means "second rule set", not "oracle".
- On device (PLAN.md table, iPhone 16 Pro, 2026-12-07) phased with one worker is 1.52x to 2.18x faster than scan and phased with two workers 1.8x to 3.7x, so scan is not the fast path on any core count.
- Retiring is larger than deleting a loop: `StreamedWorld` hardcodes scan (`Sources/SimulationCore/Session/Simulation.swift:2630`, `StreamedWorld.swift:130`) and `host-phased-schedule` moves only the Cave Run host, so the streamed run must move to phased first; every scan golden digest is re-recorded; the tests that name `.scan` (WorldTests, CaveRunTests, CaveSpawnReplayTests, CreatureDefensesTests, the StreamedWorld and StreamedRun replay tests, PhasedScheduleTests, SimBenchmarkPhasedRunTests) are rewritten; saves made under scan no longer replay.
- Keeping is cheaper now and permanent later: shared write helpers used by both paths, or a test that applies each helper to the same inputs on both paths, and every future rule change is written and verified twice.

Recommendation: retire, as a hard cutover, after `host-phased-schedule` merges.

## Scope
If scan retires (split into two goals when the answer arrives):
1. `StreamedWorld` runs on the phased schedule; streamed replay goldens re-recorded.
2. `SimulationSchedule.scan`, the scan loop in `Simulation.advance`, its helpers and `ResidentSimulation` are deleted; all golden digests re-recorded with `scripts/regenerate-golden-digests.sh`; `SaveCodec.rulesVersion` bumped; PLAN.md, README and INTERFACES.md describe one schedule.

If scan stays: one goal that makes drift impossible or visible, either shared write helpers called by both paths or a test that applies each helper to identical inputs on both paths and compares the resulting cells.

## Acceptance
- [ ] Nora's decision is recorded in PLAN.md.
- [ ] The chosen path lands with `scripts/replay-gate.sh`, `scripts/phased-replay-gate.sh` and `scripts/checks.sh` green.
- [ ] If retired: a full grep for `.scan`, `SimulationSchedule.scan` and `phasedWorkerCount` branches shows no reference to the scan path outside change records.

## Result
