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

## Result

Tests and scripts only; no `Sources/` change was needed.

- Eight `testPhasedReplay*` tests, one per `replay-gate.sh` scenario, sit next to their scan twins (CaveSpawnReplayTests Rep_1/42/64, CaveRunTests Quick/CrossSeed/WithHealth, WorldTests Fixture, CreatureDefensesTests). Each replays under `.phased(workers:)` 1, 2 and 4, records one row per tick (digest; Cave Run adds position, health and outcome) and fails at the first divergent row. Shared support is `Tests/SimulationCoreTests/PhasedReplaySupport.swift` (word FNV-1a trace digest, its own unit tests).
- `GoldenDigests.phasedTable` pins the 8 trace digests. The existing scan entries are untouched: `git diff --numstat` gives `19 0`. `scripts/regenerate-golden-digests.sh` carries the phased lines through, is byte-idempotent, and exits 1 unless exactly 8 are present.
- Gate command: `sh scripts/phased-replay-gate.sh <wt> [--tsan]`, documented in `docs/interfaces/core-grid-commands.md`. `--tsan` builds into `.build/tsan` with `--sanitize=thread` and also runs `PhasedScheduleTests` and `PhasedScheduleBoundaryTests`.
- Evidence:
  - The default gate passed 3 times with identical traces across 3 processes.
  - The TSan gate ran 26 tests with 0 failures and 0 `WARNING: ThreadSanitizer` (Release, about 27 min).
  - `replay-gate.sh` passed 8/8, and `--cross-check-only` printed 5 OK.
  - `checks.sh --quick` exited 0 (1964 xctest passed, 36 skipped; 31 swift-testing passed).
- Showcase: exempt, because this is a tests and tooling goal with no visible or behavioral change. QA was skipped: the only area is tests-infra, no QA paths changed, and the review and test evidence covers every criterion.

Unverified dimensions:
- A1: `testPhasedReplayCrossSeed_256x128` runs seed 1 only. Running seeds 1 and 42 took 4.641 s and 4.451 s, over the 3 s default-tier cap. So walk-then-fall at seed 42, 256x128, is not verified under phased; `PhasedScheduleTests` covers seed 42 at 256x128 only with a different script, on workers 1 vs 4. Follow-up: `phased-crossseed-seed42-slow-tier`.
- Default-tier timing: run alone, the slowest phased tests took 0.96 s and 1.3 s. Under the 8-job `checks.sh` run, `testPhasedReplayGoldenDigest` took 5.6 s and CrossSeed 4.2 s; their scan twins also exceed 3 s there.
- The TSan gate is a manual command that nothing runs on a recurring basis. Follow-up: `phased-tsan-recurring-gate`. TSan ran on the local macOS host only; this is not device evidence.
- Spawn-safety outcomes under phased rules are logged (all three descended), not asserted.
- `scripts/phased-replay-gate.sh` is committed as mode 644, because the unattended runner may not run chmod. Every documented invocation goes through `sh`.
