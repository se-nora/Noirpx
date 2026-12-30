---
id: checks-build-gate-selftest-saturated-residual
title: Make the build gate self-test's short limits time only the staged hang
status: todo
priority: 6
epic: tooling
depends: []
blocked-by: []
areas: [tests-infra]
group: checks-build-gate-selftest-saturated-pass
runner: claude
complexity: 5
refinement-costs: 6.09
refinement-costs-architect: 1.66
refinement-costs-manager: 4.05
refinement-costs-po: 0.38
---
## Why

On a heavily loaded machine, the build gate self-test's 8 s and 15 s limits fire
on healthy steps, so the merge gate fails and blocks deliveries of unrelated
goals. After this goal those limits time only the staged hang, so load alone
should no longer cause that failure.

The evidence is a full saturated run of `scripts/test-checks-build-gate.sh` at
peak load 80 (Result of `checks-build-gate-selftest-saturated-runs`). In T2, R1
and R2 the limit fired on a healthy earlier step, in T3 and C1 it fired before
the hang stand-in had recorded its processes, and M3's flood missed its fixed
30 s wait, so the drain was not tested. That run had 21 cases; there are now 27.

`test-suite-profile-and-prune` changed this self-test after that count: it adds the lane cases L1 to L6 and N5, moves
two assertions from R2 to L1, and runs L3's SIGINT and SIGHUP cases on the `--scripts` lanes. Count the cases again.

## Scope

Only `scripts/test-checks-build-gate.sh`, including the throwaway worktree and
fakes it writes.

- A small shim in front of `build-limit.py` in the copied template runs the
  unmodified script and does two things for a hanging case:
  - The case names its staged build. Every other build gets the product default
    limit (3600 s).
  - For the staged build, the limit's clock starts only once the stand-in is
    ready (its ready file exists), its process has exited, or the checks process
    is gone.
  With neither set, the shim passes through.
- M3: the case waits for the flood with a paced wait and then lets the stalled
  reader resume, in place of the fixed 30 s deadline. The "drain was not tested"
  note stays.
- A test-only knob `NOIRPX_SELFTEST_STALL=<fake call>:<seconds>` delays one fake
  call before it does anything, including the replay gate stubs.
- The script accepts `T2 T3 R1 R2 C1 I M3` as subset arguments (today `T2` and
  `I`). Comments that describe the limits are updated to match.
- C2 gets no code change unless a run shows its harness cap (45) is too low.
- Limits under test and queue lengths are not raised for the step under test,
  and no assertion is removed.

Out of scope: `scripts/build-limit.py`, `scripts/checks.sh` and
`scripts/hosted-test-watchdog.py`; surviving processes
(`kill-trees-fallback-survivor`); signal and exit paths of this script
(`checks-build-gate-selftest-interrupt-tail`).

## Acceptance

- `git diff --name-only main...HEAD` lists no script other than
  `scripts/test-checks-build-gate.sh`.
- Deterministic reproduction, at default priority without saturation. Each row
  fails with the knob added and no fix, and passes with the fix; both results
  are recorded.

  | Stall | Healthy step delayed | Stand-in start-up delayed |
  |---|---|---|
  | `clean-mac:17` | T2 | C1 |
  | `mac:17` | R1, R2 | T2, I |
  | `list-release:17` | R1, R2 | T3 |
  | `release-tests:17` | R2 | R1 |
  | `release-app:17` | | R2 |
  | a replay gate stub, 17 s | R2 | |

- `mac:35` with case M3 prints the "drain was not tested" note before the fix
  and no note after it.
- Two scratch-copy mutants still fail: a `build-limit.py` that ignores the wait
  mark fails case I, and one that never fires the limit fails T2, T3, R1, R2 and
  C1.
- At default priority the full self-test passes, the case names are unchanged,
  and its wall time is at most 5 s above `main`'s, measured back to back at a
  stated load.
- With `git show 8d87a2d6^:scripts/checks.sh` in place of `scripts/checks.sh`,
  `main`'s self-test and the branch's report the same failure lines (one run
  each, "slow host" lines ignored).
- If a harness wait cap is changed, each hanging case's chain of wait bounds
  stays below 3600 s.
- `scripts/checks.sh <worktree> --quick` passes.
- Final check, after the items above pass: a full run of
  `taskpolicy -b sh scripts/test-checks-build-gate.sh` with exactly 8 copies of
  `yes > /dev/null`, never more. Nora granted the delivering runner
  `taskpolicy -b` and `yes` for this measurement on 2026-12-23.
  - At most three such runs in the whole pass, counting aborted and low-load
    ones. A failing script is never rerun unchanged.
  - Each run has a hard 2 h cap, ending in SIGKILL if SIGTERM is ignored. Every
    `yes` also expires by itself within 2 h, even if the wrapper dies, and is
    stopped by PID when the run ends. Surviving stand-in processes are stopped
    too. An earlier attempt ignored SIGTERM and ended with a machine reboot.
  - One qualifying run is enough: it finishes within the cap, records a peak
    1-minute load of at least 60, has no failure lines other than
    `processes still alive` (each listed in `## Result`, owned by
    `kill-trees-fallback-survivor`), and prints no M3 "drain was not tested"
    note.
  - A run that reaches load 60 but hits the cap is not a pass, even with no
    failure so far. `## Result` records its peak load and the cases finished and
    not reached. It is not repeated unless the script changed. A run at a lower
    load is recorded but proves nothing about load.
  - A healthy-step limit, a harness wait cap or M3 still failing is fixed and
    given a deterministic reproduction. If it cannot be fixed or reproduced that
    way, the goal is blocked.
  - If no run qualifies because the load was not reached, the cap was hit, or
    the runner refuses `taskpolicy -b` or `yes`, deliver on the deterministic
    evidence and write "full saturated pass: unverified" with the reason in
    `## Result`. Any fix made after the last saturated run is also listed as
    unverified under load.

No showcase scenario: test tooling only.

## Result

Written at delivery.
