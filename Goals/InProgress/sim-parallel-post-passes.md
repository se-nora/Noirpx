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

`SimBenchmark --tick-passes` prints the time of every pass of a phased tick on
the five scenes with four workers. The command, the table (median of three runs)
and the verdict are in PLAN.md, "Serial share of a phased tick".

Two serial rows reach 15% of the P50 tick, both only on the cave scenes:

| Row | Share of the P50 tick | Follow-up in `Goals/Planning/` |
| --- | --- | --- |
| `runLogic` (cave run logic around the simulation tick) | 40.0% on `idle_cave`, 20.5% on `cave_run_512x256` | `cave-run-logic-cost` |
| `materialSetup` (serial setup of the four phases) | 18.7% on `cave_run_512x256` | `phased-material-setup-cost` |

- Borderline: `tableCommit`, 12.9% on `idle_cave` and 11.9% on
  `cave_run_512x256`. No follow-up. `materialSetup` fell to 17.9% in one run,
  inside the 12 to 18% band.
- Dense scenes: no serial row exceeds 1.8%. Load understates these shares, but
  against quieter runs the largest is still only 4.1 to 5.9%.
- The passes after the material pass, `explosions` to `chunkSleep`, take at most
  0.1% each, so these scenes give no reason to parallelise them.
- Not exercised: explosions, projectiles, debris and rigid bodies. No published
  work seen in any scene and no flash published, so their cost when busy is
  unknown.

Measured with a counting audio sink attached. The tick compares with
`--phased --audio-sink`, not with the default `--phased`. The sink only counts
events, so the cost of the real audio player is not included.

Checks, against the merge base `9bb35e956`:

- `SimBenchmark --digest`: all nine scene digests equal the merge base's (its
  captured output, not alternating binaries). Hooked and unhooked digests are
  equal.
- `scripts/phased-replay-gate.sh`: eight replay tests passed; under
  ThreadSanitizer the same, plus the `PhasedSchedule` and
  `StreamedPregeneration` suites, with 0 warnings.
- Instructions retired, `--phased` at one worker, median of three: 1.0006 to
  1.0051 of the merge base on the five scenes.
- `scripts/checks.sh --quick` with the warning gate: 5145 XCTest passed (61
  skipped) and 67 Swift Testing tests passed.

Open minor review findings on the PLAN.md section, recorded in
`cave-run-logic-cost` to be fixed there:

- The test build executes 0.4 to 4 percent more instructions, not "1 to 4".
- The load averages before run 3 are in no retained file; they come from the
  measurement run's command output.
- The "quieter" tick figures (665, 5586, 119289, 109657 µs) are per-scene
  medians of three `--phased` runs of the merge base, which the text should say.

Not verified:

- Timings on a quiet machine. Recorded load averages were about 60 to 240, and
  the hooked tick was 0.72 to 1.29 times the unhooked one.
- iPhone cost. These are local Mac figures.
- Streamed-world cost. All five scenes are small worlds.
- What costs the time inside the two named rows. Neither is split further.
- A launch of the macOS app. The permission system refused both launch routes
  (the Debug binary with `--muted`, and `noirpx-headless` with `--app`), and
  the separate Debug `xcodebuild` for it was stopped while still queued. The
  `checks.sh --quick` run above did build the macOS Debug app.

No showcase: measurement tooling.
