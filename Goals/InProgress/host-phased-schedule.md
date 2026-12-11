---
id: host-phased-schedule
title: Run the host simulation on the phased schedule
status: inprogress
priority: 14
complexity: 6
track: perf
depends: [phased-replay-suite-verification, audio-material-contact-phased]
blocked-by: []
areas: [host, simulation-worker]
runner: claude
---

## Why
Project-owner direction (2026-11-25): "we should parallelize the calculations". `SimulationSchedule.phased(workers:)` exists in the simulation core, but the game still runs the scan schedule, so players get none of the measured 2-2.8x material-pass speedup.

## Scope
The host builds every CaveRun (new run, restart, restore, next level, sanctuary enter/exit) with `.phased(workers: N)`. N comes from one host setting (for example `min(4, activeProcessorCount)` clamped to 1...64); the implementer picks it and states why. Extend `SimBenchmark --phased` to idle_cave and cave_run_512x256 so the cost on sparse, game-like worlds is measured (the four phase barriers cost about 1 ms per tick). Update the docs that say the host stays on scan (docs/interfaces/core-grid-commands.md, docs/interfaces/cave-world-and-cave-run.md, PLAN.md). The scan path and the core default stay unchanged.

## Acceptance
- Host-level tests show the phased schedule with N workers after new run, restart, restore and level change.
- Same seed and inputs give identical host snapshot digests with N=1 and N=4 (headless test).
- Local Release P50 and P95 for scan vs phased-N on the three dense scenes, idle_cave and cave_run_512x256 are recorded as local results; phased-N P95 is no worse than scan on idle_cave and cave_run_512x256.
- Replay gate 8/8 and `scripts/checks.sh <wt> --quick` exit 0; the iOS Simulator build passes.
- Visual check: the Release macOS app launches and Cave Run plays with sand and liquids moving (capture); the instance is closed afterwards. Showcase not required (performance pass).

## Result
**Worker count:** `SimulationWorker.hostPhasedWorkerCount` is 2 when `ProcessInfo.processInfo.activeProcessorCount >= 2`, otherwise 1. A worker fixes its count once at construction (`init(phasedWorkerCount:)` defaults to it; tests pass 1 and 4), and every Cave Run it builds or restores (new run, restart, restore, next level, sanctuary enter and exit) runs `.phased(workers:)` with that count. Why 2: on the iPhone 16 Pro (2026-12-07) 2 workers beat 4 on `cave_run` and `sand_avalanche` in both runs, and 2 and 4 traded wins on the dense liquid scenes (PLAN.md, device results).

**Host tests** (`AppleHostTests/HostPhasedScheduleTests`, hosted Release, 7 passed): `testHostWorkerCountIsTwoOnMultiCoreMachinesAndDefaultsNewRuns` (pins the 2-or-1 rule), `testNewRunUsesPhasedSchedule`, `testRestartUsesPhasedSchedule`, `testLoadRunUsesPhasedSchedule` (production save path into a second worker), `testNextLevelUsesPhasedSchedule`, `testSanctuaryEnterExitUsesPhasedSchedule`, each performing the transition through the worker, checking it happened and then the worker count; `testOneAndFourWorkersPublishIdenticalSnapshots` drives two workers (1 and 4) with the same seed, a sand stroke and 300 ticks of movement and jump input, compares published digest, character position and level every tick, and fails if fewer than 21 distinct digests or positions occur.

**Local Release results** (Apple M3, 8 cores, macOS 27.2.1, Xcode 27.2, measured 2026-12-11): Release `SimBenchmark --phased`; local Mac numbers, not device evidence. Fifteen whole invocations ran back to back at normal priority (31, nice 0) while other worktrees' builds and tests loaded the machine; the first five were warm-ups and are discarded. Each value is the median over the ten measured invocations of that invocation's 600-tick P50, P95 or maximum tick time in µs; P95 spread is (largest − smallest) / median of those ten P95 values. Every invocation ended each phased scene on one digest at 1, 2 and 4 workers. The host world is 1024×512; `idle_cave` is 256×128 and `cave_run_512x256` 512×256.

| Scene | Schedule | Workers | P50_TICK_US | P95_TICK_US | MAX_TICK_US | P95 spread |
| --- | --- | --- | --- | --- | --- | --- |
| sand_avalanche | scan | 0 | 27258 | 38807 | 86064 | 252.8% |
| sand_avalanche | phased | 1 | 9245 | 15635 | 22080 | 200.0% |
| sand_avalanche | phased | 2 | 6324 | 10386 | 43936 | 287.2% |
| sand_avalanche | phased | 4 | 5922 | 7398 | 16572 | 233.4% |
| water_oil_pool | scan | 0 | 298893 | 537805 | 933982 | 100.4% |
| water_oil_pool | phased | 1 | 174138 | 263922 | 427569 | 186.5% |
| water_oil_pool | phased | 2 | 97431 | 164437 | 262586 | 170.5% |
| water_oil_pool | phased | 4 | 69893 | 87791 | 170498 | 116.4% |
| fire_oil_burn | scan | 0 | 340871 | 726785 | 1341279 | 100.3% |
| fire_oil_burn | phased | 1 | 183403 | 354930 | 531251 | 127.2% |
| fire_oil_burn | phased | 2 | 106372 | 170566 | 301107 | 200.6% |
| fire_oil_burn | phased | 4 | 71489 | 106402 | 178503 | 215.0% |
| idle_cave | scan | 0 | 491 | 595 | 768 | 52.9% |
| idle_cave | phased | 1 | 356 | 406 | 800 | 63.8% |
| idle_cave | phased | 2 | 295 | 427 | 679 | 138.2% |
| idle_cave | phased | 4 | 293 | 399 | 548 | 277.8% |
| cave_run_512x256 | scan | 0 | 1919 | 2272 | 3632 | 1060.7% |
| cave_run_512x256 | phased | 1 | 1229 | 1557 | 2246 | 1066.4% |
| cave_run_512x256 | phased | 2 | 892 | 1420 | 2032 | 794.5% |
| cave_run_512x256 | phased | 4 | 885 | 1217 | 2353 | 916.6% |

**Sparse regression gate** (phased-2 P95 ≤ scan P95 × 1.05 on `idle_cave` and `cave_run_512x256`): the medians give 427 / 595 = 0.72 and 1420 / 2272 = 0.63, and each half of the measured invocations alone also puts phased-2 below scan (0.90 and 0.66, then 0.59 and 0.45). Within single invocations, phased-2 P95 exceeded scan P95 × 1.05 once in ten on `idle_cave` (851 against 790, 1.08) and never on `cave_run_512x256`. The spread between invocations of the same configuration is 53% to 1067% (on `cave_run_512x256` one invocation measured scan P95 25714 and phased-2 P95 11937), far wider than the gate's 5% margin, so this measurement neither passes nor fails the gate; the host runs on 2 workers.

**Other checks run:** `swift test` filter `PhasedSchedule` in release (21 passed); `scripts/phased-replay-gate.sh` (8 replay tests passed); `scripts/warning-gate.py` on those build logs (all baselined).

**BLOCKED, do not merge yet:** the phased schedule emits no material-contact events (`docs/interfaces/materials-reactions.md`, "The phased schedule is silent"), so Cave Run would lose its contact sounds (lava on water, acid, water quench) until `audio-material-contact-phased` lands.

**Behavior change:** saves made under the scan schedule now continue under phased rules when loaded in the app, so they evolve differently from before.

**Pending:** visual check of the Release app on the final code, `scripts/checks.sh`, iOS Simulator build, a benchmark run on an idle machine.
