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

**Host tests** (`AppleHostTests/HostPhasedScheduleTests`, hosted Release, 8 passed): `testHostWorkerCountIsTwoOnMultiCoreMachinesAndDefaultsNewRuns` (pins the 2-or-1 rule), `testNewRunUsesPhasedSchedule`, `testRestartUsesPhasedSchedule`, `testLoadRunUsesPhasedSchedule` (production save path into a second worker), `testNextLevelUsesPhasedSchedule`, `testSanctuaryEnterExitUsesPhasedSchedule`, each performing the transition through the worker, checking it happened and then the worker count; `testOneAndFourWorkersPublishIdenticalSnapshots` drives two workers (1 and 4) with the same seed, a sand stroke and 300 ticks of movement and jump input, compares published digest, character position and level every tick, and fails if fewer than 21 distinct digests or positions occur; `testPhasedCaveRunDeliversMaterialContactToAudioSink` gives a host-count worker a recording audio sink, paints a solid cup with lava beside water above the character and asserts the lava-on-water `materialContact` at the water cell reaches the sink within 5 ticks (it fails when the phased material pass is made to skip contact collection).

**Local Release results** (Apple M3, 8 cores, macOS 27.2.1, Xcode 27.2, measured 2026-12-11): Release `SimBenchmark --phased --audio-sink`, so both schedules collect material contacts as the app host does; local Mac numbers, not device evidence. Fifteen whole invocations ran back to back at normal priority (31, nice 0) while other worktrees' builds and tests loaded the machine (1-minute load average mostly 5 to 15 at invocation start and end, peaks 29 and 49); the first five were warm-ups and are discarded. Each value is the median over the ten measured invocations of that invocation's 600-tick P50, P95 or maximum tick time in µs; P95 spread is (largest − smallest) / median of those ten P95 values. Every invocation ended each phased scene on one digest at 1, 2 and 4 workers, and each configuration played the same number of audio events in every invocation (phased identical at 1, 2 and 4 workers: 3744 on `fire_oil_burn`, 57 on `idle_cave`, 332 on `cave_run_512x256`). The host world is 1024×512; `idle_cave` is 256×128 and `cave_run_512x256` 512×256.

| Scene | Schedule | Workers | P50_TICK_US | P95_TICK_US | MAX_TICK_US | P95 spread |
| --- | --- | --- | --- | --- | --- | --- |
| sand_avalanche | scan | 0 | 24185 | 34645 | 77926 | 405.2% |
| sand_avalanche | phased | 1 | 8820 | 10334 | 45731 | 565.8% |
| sand_avalanche | phased | 2 | 6443 | 10153 | 12971 | 460.3% |
| sand_avalanche | phased | 4 | 5936 | 8933 | 41199 | 299.1% |
| water_oil_pool | scan | 0 | 313870 | 536651 | 1142409 | 146.9% |
| water_oil_pool | phased | 1 | 160756 | 228202 | 378421 | 82.5% |
| water_oil_pool | phased | 2 | 86409 | 134762 | 242122 | 120.3% |
| water_oil_pool | phased | 4 | 69276 | 109517 | 229509 | 133.5% |
| fire_oil_burn | scan | 0 | 275723 | 729272 | 1549151 | 184.5% |
| fire_oil_burn | phased | 1 | 175218 | 297695 | 897715 | 327.8% |
| fire_oil_burn | phased | 2 | 102230 | 202442 | 325504 | 88.7% |
| fire_oil_burn | phased | 4 | 71787 | 105706 | 210540 | 209.1% |
| idle_cave | scan | 0 | 512 | 646 | 1014 | 1872.1% |
| idle_cave | phased | 1 | 357 | 437 | 606 | 859.7% |
| idle_cave | phased | 2 | 350 | 449 | 882 | 3606.5% |
| idle_cave | phased | 4 | 327 | 449 | 783 | 587.8% |
| cave_run_512x256 | scan | 0 | 1907 | 2340 | 3000 | 315.9% |
| cave_run_512x256 | phased | 1 | 1047 | 1297 | 2238 | 522.9% |
| cave_run_512x256 | phased | 2 | 700 | 1031 | 4030 | 2639.7% |
| cave_run_512x256 | phased | 4 | 777 | 940 | 1618 | 3066.6% |

**Sparse regression gate** (phased-2 P95 ≤ scan P95 × 1.05 on `idle_cave` and `cave_run_512x256`): the medians give 449 / 646 = 0.70 and 1031 / 2340 = 0.44, and each half of the measured invocations alone also puts phased-2 below scan (0.67 and 0.41, then 0.65 and 0.46). Within single invocations, phased-2 P95 exceeded scan P95 × 1.05 three times in ten on `idle_cave` (16434 against 12548, 1.31; 2993 against 1763, 1.70; 1176 against 909, 1.29) and once on `cave_run_512x256` (27851 against 4459, 6.25), always in invocations where scan P95 itself was 1.4 to 19 times its median, so load hit both schedules; in the other invocations phased-2 P95 was 0.54 to 0.81 of scan on `idle_cave` and 0.34 to 0.79 on `cave_run_512x256`. The spread between invocations of the same configuration is 82% to 3607%, far wider than the gate's 5% margin, so this measurement neither passes nor fails the gate; the host runs on 2 workers.

**Other checks run** (final code, HEAD e6ece926 rebased on main): `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` exit 0 (warning-gate self-tests, mac-debug test build, iOS Simulator build, package-release with 0 warnings, 2547 XCTest passed 40 skipped, 31 Swift Testing passed, replay-gate cross-check, test inventory, simcore-layout and edit-convention checks); `scripts/phased-replay-gate.sh` (8 replay tests passed); `run-unit-tests.py -c release --filter PhasedSchedule` (20 XCTest passed); host `xcodebuild test -only-testing:AppleHostTests/HostPhasedScheduleTests` (Release, 8 tests, 0 failures). Mutation check: with contact collection switched off on the phased branch in `Simulation.swift`, `testPhasedCaveRunDeliversMaterialContactToAudioSink` failed; the change was reverted.

**Contact sounds:** Cave Run keeps its material-contact sounds on the phased schedule; the merged `audio-material-contact-phased` covers the core and `testPhasedCaveRunDeliversMaterialContactToAudioSink` covers the host.

**Behavior change:** saves made under the scan schedule now continue under phased rules when loaded in the app, so they evolve differently from before.

**Visual check:** UNVERIFIED (recorded with goalq.py visual). The Release app was driven headless in Cave Run on the final code (build/launch/host-phased-cave-2/, picker confirmed Sand selected, sand painted by drags, captures 1.5 s apart): the Cave Run scene renders and plays on the phased schedule (HP/MP/LV/FL bars, character, lit lava, painted material), but the cave is dark and falling sand was not clearly visible as movement between two captures, so the movement criterion is not shown by pictures. Movement and determinism are covered by the host tests above (the 1-vs-4-worker test requires at least 21 distinct digests and positions over 300 ticks) and the replay gate.

**Showcase scenario:** none added; this is a performance and scheduling pass whose rules are the existing phased rules (exempt in AGENTS.md "Showcase scenarios"). **Not verified:** a benchmark run on an idle machine (the sparse-gate paragraph above says why the gate is undecided); physical-iPhone behavior (not requested).
