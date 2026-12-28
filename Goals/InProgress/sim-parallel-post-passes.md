---
id: sim-parallel-post-passes
title: Measure the serial share of a phased tick, pass by pass
status: inprogress
priority: 40
complexity: 4
track: perf
depends: [host-phased-schedule]
blocked-by: []
areas: [sim-engine, tests-infra]
runner: claude
---

## Why
Only the material pass runs on the phased schedule. Pending explosions, projectiles, debris, rigid bodies and the chunk sleep loop run serially after it, so the serial remainder caps what more workers can gain, and nobody has measured which pass dominates. This spike takes that measurement so the next performance goal is chosen from numbers (PLAN.md performance budget).

## Scope
- Measurement only. A per-pass timing table for one phased tick, split into: material pass (phased), worker merge (`mergePhasedWorkers`), `processPendingExplosions`, `advanceProjectiles`, `advanceDebris`, `advanceRigidBodies`, the sleep loop, and snapshot publication.
- `SimulationCore` must not read wall-clock time. The core exposes an optional pass-boundary hook (a closure or protocol called with a pass identifier at each boundary, absent by default and free when absent); `SimBenchmark` supplies the clock. The hook does not change simulation results.
- A `SimBenchmark` mode or an extension of `--phased` prints P50 and P95 per pass with 4 workers on: the three dense `--phased` scenes (`PhasedBenchmark.swift:70-72`) and the `idle_cave` and `cave_run_512x256` scenes that `host-phased-schedule` adds to that mode.
- The table and the verdict go into PLAN.md: every pass that takes at least 15% of the P50 phased-4 tick on any scene is named, with a one-paragraph sketch of how it could run on a worker-count-independent schedule.
- For each named pass, add one `Goals/Planning/` file with the measured share as its Why. If no pass reaches 15%, PLAN.md records that the post passes are not worth parallelizing at current scene sizes.

Non-goals: parallelizing anything, changing pass order, iPhone measurement (local numbers only, labelled as such).

## Acceptance
- [ ] The benchmark command prints the per-pass table for the five scenes; the command and the table are in PLAN.md.
- [ ] With the hook absent, `SimBenchmark --digest` and `scripts/phased-replay-gate.sh` give the same digests as `main`; with the hook present, the digests are also identical (a test asserts it on one scene).
- [ ] `grep -rn` shows no clock or time API under `Sources/SimulationCore`.
- [ ] The Result states either the follow-up Planning goal ids, one per pass at or above 15%, or "no pass >= 15%".
- [ ] No showcase scenario: measurement tooling.

## Result
