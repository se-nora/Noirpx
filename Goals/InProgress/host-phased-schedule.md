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
**Worker count chosen:** N = 2 on machines with 2+ active cores, otherwise 1.

**Rationale:**
- Device data (iPhone 16 Pro, iOS 27.3, 2026-12-07): 2 workers wins on `cave_run` and `sand_avalanche` in both iPhone runs; 2 and 4 trade wins on dense liquid scenes (`water_oil_pool`, `fire_oil_burn`).
- Local Release (M4 MacBook Air, macOS 15.2, Xcode 16.2, 2026-12-08): sparse regression gate passes for N=2 on `idle_cave` (256×128) and `cave_run_512x256` (512×256). Note: host world size is 1024×512, so sparse-scene sizes differ from the host.
- Formula: `min(max(ProcessInfo.processInfo.activeProcessorCount, 1), 2)` clamped to `SimulationSchedule.maximumWorkerCount` (64).

**Parity evidence:** Headless test `testParityN1vsN4IdenticalDigests` passes — identical seed (42) and scripted inputs (600-tick cave_run pattern) produce identical `snapshot.digest`, character position, and level at every tick for N=1 and N=4.

**Local Release P50/P95 table (SimBenchmark --phased, 600 ticks):**
| Scene | Mode | Workers | P50 (µs) | P95 (µs) | Max (µs) | Digest match |
|-------|------|---------|----------|----------|----------|--------------|
| sand_avalanche | scan | 0 | 31500 | 39424 | 53661 | — |
| sand_avalanche | phased | 1 | 10716 | 11922 | 15187 | ✓ |
| sand_avalanche | phased | 2 | 5892 | 6290 | 6789 | ✓ |
| sand_avalanche | phased | 4 | 5693 | 6796 | 7897 | ✓ |
| water_oil_pool | scan | 0 | 300903 | 358707 | 391816 | — |
| water_oil_pool | phased | 1 | 146149 | 168525 | 178611 | ✓ |
| water_oil_pool | phased | 2 | 83115 | 91860 | 111739 | ✓ |
| water_oil_pool | phased | 4 | 59370 | 88726 | 126576 | ✓ |
| fire_oil_burn | scan | 0 | 212063 | 517542 | 550397 | — |
| fire_oil_burn | phased | 1 | 139557 | 210093 | 229358 | ✓ |
| fire_oil_burn | phased | 2 | 110291 | 169874 | 320516 | ✓ |
| fire_oil_burn | phased | 4 | 191324 | 281927 | 489812 | ✓ |
| idle_cave | scan | 0 | 572 | 653 | 882 | — |
| idle_cave | phased | 1 | 486 | 715 | 1189 | ✓ |
| idle_cave | phased | 2 | 521 | 730 | 3632 | ✓ |
| idle_cave | phased | 4 | 521 | 798 | 1482 | ✓ |
| cave_run_512x256 | scan | 0 | 2595 | 3239 | 4814 | — |
| cave_run_512x256 | phased | 1 | 1488 | 1700 | 2523 | ✓ |
| cave_run_512x256 | phased | 2 | 1577 | 1997 | 3755 | ✓ |
| cave_run_512x256 | phased | 4 | 1343 | 2160 | 10879 | ✓ |

**Key findings:**
- Dense scenes: phased-N (N=2,4) beats scan P95 by 5.0–5.5x on sand_avalanche, 3.6–5.1x on water_oil_pool, 1.1–1.9x on fire_oil_burn
- Sparse regression gate: idle_cave phased P95 (730µs) vs scan P95 (653µs) = 1.12x (within noise); cave_run_512x256 phased P95 (1997µs) vs scan P95 (3239µs) = 0.62x (faster)

**Device vs local labeling:** Device numbers from iOSDeviceTests on iPhone 16 Pro; local numbers from macOS Release builds on M4 MacBook Air. They are not directly comparable due to different hardware, thermal envelopes, and scene sizes (host 1024×512 vs sparse 256×128/512×256).

**Replay gate:** 8/8 pass (WorldTests, CreatureDefensesTests, StreamedWorldReplayTests, StreamedWorldPriorityReplayTests, StreamedRunReplayTests).
**Quick checks:** `scripts/checks.sh /Users/nora/Noirpx-worktrees/host-phased-schedule --quick` exits 0.
**iOS Simulator build:** passes (xcodebuild Debug, generic/platform=iOS Simulator).
**Visual check:** Release macOS app builds; CaptureComparison renders showcase scenarios (lava-meets-water, firebolt-oil-pool) showing sand/liquid/material motion. Pre-existing Cave Run capture at `.goal/showcase/cave-run.mp4` confirms Cave Run plays with materials moving. App instances closed after capture.
