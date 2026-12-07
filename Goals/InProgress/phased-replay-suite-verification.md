---
id: phased-replay-suite-verification
title: Verify the phased schedule on the replay suite and under ThreadSanitizer
status: inprogress
priority: 12
complexity: 4
track: perf
depends: [sim-parallel-chunks]
blocked-by: []
areas: [tests-infra]
runner: claude
---

## Why
sim-parallel-chunks proved worker-count independence of `SimulationSchedule.phased(workers:)` on test scenes and the three dense benchmark scenes, not on the replay suite, and no race detector has run the phased kernel. Both gaps close before the host runs the phased schedule.

## Scope
Run the 8 scripted inputs of `scripts/replay-gate.sh` under `.phased(workers:)` with 1, 2 and 4 workers, comparing digests after every tick. Pin phased golden digests for those 8 scenarios as new entries; existing scan entries stay byte-identical. Add one gate command that runs these tests. Run `PhasedScheduleTests`, `PhasedScheduleBoundaryTests` and the new phased replay tests under ThreadSanitizer (`swift test --sanitize=thread --filter ...`). Tests and scripts only; a defect TSan finds is fixed minimally in `Sources/` and reported.

## Acceptance
- All 8 replay scenarios give identical per-tick digests for phased workers 1, 2 and 4 (test output).
- 8 phased golden digests are pinned; the scan entries in GoldenDigests.swift are unchanged (`git diff`).
- The ThreadSanitizer run of the phased tests reports 0 warnings, raw log in evidence.
- `scripts/replay-gate.sh` still passes 8/8; `scripts/checks.sh <wt> --quick` exits 0.
