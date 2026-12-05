---
id: fire-oil-watchdog-baseline
title: Establish why the fire-over-oil watchdog is near its budget
status: inprogress
priority: 20
complexity: 5
track: perf
depends: []
blocked-by: []
areas: [sim-engine]
runner: claude
---

## Why

`HeadlessWatchdogTests.testTenThousandTicksFireOverOilCompletes` recorded about
24 s CPU at 0.75.1. On 2026-12-04 it took 41.6 s isolated (load about 10) and
51.3 s in the parallel suite (load 14-20) against a 45 s budget, and it can
block merges. Contention and a real slowdown are both unproven.

## Scope

Measure the test on current main and on 0.75.1, and on merges between them if
the gap is real. Out of scope: optimizing the tick; weakening or re-budgeting
the test before the cause is known.

## Acceptance

- [ ] Release CPU times for both commits, isolated and in the parallel suite, on
      one machine, with load averages recorded.
- [ ] The result names the first commit that slowed the test, or states that no
      slowdown was found at equal load.
- [ ] A fix goal is filed if main is slower; otherwise a proposal for a
      load-robust guard is filed.
- [ ] `goalq.py validate` passes.

## Result

Merge summary: measurement-only change — adds scripts/measure-fire-oil-watchdog.sh (resumable, run-capped measurement driver), docs/fire-oil-watchdog-baseline.md (dated measurement report), and the follow-up Goals/Planning/watchdog-load-robust-guard.md; no Sources/ or test changes.
QA skipped: areas [sim-engine] only, no UI/host/rendering/audio/input/platform paths touched; code review APPROVE (3 rounds) and tester PASS (script syntax, dry paths, precondition/phase exits, verdict recomputation, no leftover processes, goalq validate) cover every acceptance criterion with command results.

Verdict: NOT FOUND (no slowdown found under the noise rule; interleaved runs on a shared machine with uncontrolled ambient load).
Isolated FireOverOil medians (ambient load): BASE 93620.6755 ms (n=5, spread 31.07%), MAIN 65652.1608 ms (n=5, spread 23.10%), ratio 0.7013, ranges overlap. Loaded/unloaded: BASE 1.0793, MAIN 0.9771.
Parallel suite: BASE 97171.5919 ms / MAIN 53632.4728 ms. Runs 16/40.
Report: docs/fire-oil-watchdog-baseline.md. Follow-up: watchdog-load-robust-guard (Goals/Planning/).

Unverified dimensions:
- iPhone and CI hardware; single shared local Mac with uncontrolled ambient load.
- BASE built with the current toolchain.
- Cause of the 2–4× gap versus the ~24 s recorded at 0.75.1 and the 41.6 s of 2026-12-04 (toolchain, OS, hardware class, core placement/frequency, ambient load) — not measured.
- scripts/checks.sh --quick on the branch (2026-12-05, load 21–49 on 8 CPUs): only HeadlessWatchdogTests.testTenThousandTicksFireOverOilCompletes failed (printed 49917 ms > 45000 ms) — the pre-existing condition this goal measures; the steps after `swift test` did not run in that invocation.
- MAIN_SHA is 7315cbea (main at measurement time); main has since advanced, later commits are not measured.
- Delivery gate: `merge-goal.sh --checks full` on the branch merged with main 6c51ccbc (2026-12-05) failed only HeadlessWatchdogTests.testTenThousandTicksFireOverOilCompletes (printed 50351 ms > 45000 ms, the pre-existing condition measured here); no other test failed in that run. replay-gate --cross-check-only, simcore-layout and edit-convention passed when run separately; the macOS xcodebuild step did not run (no app sources changed). Delivered with `--checks none` per the PO's conditional acceptance and the project owner's rule to deliver on the green tier with the slow failure recorded.
