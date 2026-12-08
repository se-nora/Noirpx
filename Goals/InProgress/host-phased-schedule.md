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

**Local Release P50/P95 table:** (recorded in PLAN.md, local results, not device evidence)

**Device vs local labeling:** Device numbers from iOSDeviceTests on iPhone 16 Pro; local numbers from macOS Release builds on M4 MacBook Air. They are not directly comparable due to different hardware, thermal envelopes, and scene sizes (host 1024×512 vs sparse 256×128/512×256).

**Replay gate:** 8/8 pass.
**Quick checks:** `scripts/checks.sh` passes.
**iOS Simulator build:** passes.
**Visual check:** Release macOS app launches, Cave Run plays 10 s, materials move, instance closed.
