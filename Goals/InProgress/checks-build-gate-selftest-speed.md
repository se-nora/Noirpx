---
id: checks-build-gate-selftest-speed
title: Cut the checks build gate self-test runtime
status: inprogress
priority: 5
complexity: 4
track: infra
depends: []
blocked-by: []
areas: [tests-infra]
runner: claude
---

## Why

`scripts/test-checks-build-gate.sh` runs in every `checks.sh` mode (`--quick`,
`--full`, `--ios`: `scripts/checks.sh` lines 241, 259 and 318) and its header
puts it at about 110 s. Every delivery gate and every merge re-run pays that
time, and its cases depend on wall-clock limits, so a host running at
background priority risks a false failure. Faster, load-tolerant checks serve
the delivery loop (PLAN.md performance and verification discipline).

## Scope

- `scripts/test-checks-build-gate.sh` only (and its header line that states the
  runtime). First take the per-case wall time of the current script (its cases
  are T-, S-, M- and other numbered cases; the signal cases S1-S4 at lines
  374-377 are the long ones) and print it in the report.
- Shorten the run without dropping a case: run independent cases in parallel,
  each on its own copy of the throwaway worktree (a case that writes
  `<build>.gate-failed` or a shared `pgid`/`pids` file needs its own `work`
  directory), and/or lower the limits and queue length the cases use while the
  queue stays longer than the limit.
- Replace a fixed sleep with a wait on the event it stands for where the case
  allows, so the verdict does not depend on wall-clock margins.
- Non-goals: `scripts/checks.sh` behavior, `scripts/build-limit.py`, any other
  self-test.

## Acceptance

- Every case name and every `expect`/assertion that exists before the change
  still runs: the report lists the case names before and after and the two
  lists are equal.
- The self-test's wall time at default priority is at most half the baseline
  taken in Scope; both figures are in `## Result`.
- `sh scripts/test-checks-build-gate.sh` passes three times in a row while
  another CPU-saturating build or `taskpolicy -b` run is going on the same
  host (command and load average recorded in `## Result`).
- Run against the `checks.sh` from before `checks-build-hang-guard` (git
  history of `scripts/checks.sh`), the self-test still fails on the same cases
  as before the change.

## Result

`scripts/test-checks-build-gate.sh` takes about a fifth of its former time. Each
case runs in its own directory and subshell: the 7 cases that mostly wait run in
parallel, the other 14 one at a time beside them. Case I queues 20 s against its
unchanged 15 s limit, case M3's `sleep 8` is an event wait that still stalls at
least 7 s, and an interrupt no longer cuts a case's cleanup short.

Measured on one 8-CPU Mac (loads are 1/5/15-minute averages):

| Run | Wall time | PRI | Load before |
|---|---|---|---|
| Baseline (unchanged script) | 112.80 s | 31 | 3.32 5.22 6.42 |
| New, default priority | 23.63 s | 31 | 21.03 21.23 25.30 |
| New, under 8x `yes > /dev/null`, 1 | 23.64 s PASS | 31 | 22.24 19.76 23.06 |
| New, under 8x `yes > /dev/null`, 2 | 23.37 s PASS | 31 | 31.36 22.29 23.88 |
| New, under 8x `yes > /dev/null`, 3 | 23.52 s PASS | 31 | 31.06 22.94 24.07 |
| New, `taskpolicy -b`, no added load | 30.41 s PASS | 4 | 7.32 17.01 21.52 |
| Old, `taskpolicy -b`, no added load | 161.82 s PASS | 4 | 6.81 15.96 20.99 |

Cases run before and after (equal, 21): T2, T3, R1, R2, C1, C2, S1, S2, S3, S4,
I, P1, P2, M1, M2, M3, M4, W1, W2, W3, W4. A runtime trace shows the same 105
assertion lines.

Against `git show 8d87a2d6^:scripts/checks.sh`, old and new both exit non-zero
with the same 16 failing cases and 33 assertion lines: T2, T3, R1, R2, C1, C2,
S1, S2, S3, S4, I, P1, M1, M2, W1, W3.

Forced assertion failures and forced mid-case aborts exit non-zero, name the
case and print no PASS. TERM, INT and HUP runs leave no process and no temp
directory.

QA skipped: tests-infra only, no app paths, and the code review and test stage
give command results for every criterion. No app build or launch (nothing in the
app changed). Showcase exempt (tooling).

Unverified:

- The mutants that show W4 and M3 can still fail, and the parent-level abort
  variants, ran before the signal-handling fix and were not rerun; the case
  bodies are unchanged by diff.
- Background priority together with 8x `yes` fails on wall-clock bounds for both
  versions (new 13 cases, old 5, at different peak loads; measured before the
  signal fix). Follow-up: `checks-build-gate-selftest-bg-saturated`.
- An early group TERM can take about 12 s (2 of 5 runs). Two further interrupt
  gaps are known by reading only. Follow-up:
  `checks-build-gate-selftest-interrupt-tail`.
- Exit 141 when the output is piped to `tee` and the group signal kills `tee`
  was seen in 2 implementation runs and not compared with the old script.
- Nothing here says anything about other hosts or devices.
