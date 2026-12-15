---
id: checks-build-gate-selftest-bg-saturated
title: Make the build gate self-test pass at background priority under CPU saturation
status: inprogress
priority: 5
complexity: 5
track: infra
depends: []
blocked-by: []
areas: [tests-infra]
runner: claude
---

## Why

Delivery sessions run at background priority (PRI 4). Under `taskpolicy -b`
with 8 copies of `yes > /dev/null` on 8 CPUs, `scripts/test-checks-build-gate.sh`
fails only on wall-clock bounds (60/120 s timeouts and "the fake never hung"),
both before and after `checks-build-gate-selftest-speed`: the parallel version
in 13 cases (2238 s, peak load 49), the serial version in 5 (1269 s, peak load
91). The two peak loads differ, so the counts are not a comparison. A busy
delivery host can therefore fail a merge gate falsely.

## Scope

- `scripts/test-checks-build-gate.sh` only. Find which waits in the failing
  cases measure host scheduling rather than the behavior under test (the run's
  own timeouts and the waits for the fake build to hang), and turn them into
  event waits or bounds that grow with the measured slowdown.
- A case's limit stays below its queue length; no limit is raised just to
  absorb load.
- The parallel group may be made smaller at background priority if that is
  measured to help.

## Acceptance

- `taskpolicy -b sh scripts/test-checks-build-gate.sh` passes three times in a
  row while 8 copies of `yes > /dev/null` run on 8 CPUs. Command, 1-minute load
  before each run, priority and wall times are in `## Result`.
- At default priority without added load the wall time stays at or under 25 s.
- The 21 case names, and the set of cases failing against
  `git show 8d87a2d6^:scripts/checks.sh`, are unchanged.
- A mutant that removes each relaxed wait's underlying condition still fails
  only that case.

## Result

Delivered on the green fast tier with the saturated acceptance unverified
(accept-with-limits outcome 3, set before the runs). Only
`scripts/test-checks-build-gate.sh` changed. Its own waits now extend with the
measured host slowdown. The limits under test did not change.

How a wait extends: when a harness wait reaches its base bound, a probe times
three rounds of `sh -c :`, `git --version` and `python3 -S -c ''`. The factor is
f = ceil(slowest round ms / 150), at most 29; a probe start that takes over 10 s
reads as 29. The bound grows only when f is higher than the factor already
used. A failed probe, or a factor that does not grow, fails the wait as before.
Polls are max(f, base poll) tenths of a second apart. The run prints
`test-checks-build-gate: slowdown factor <max> (cap 29, unit 150 ms)`.

| Wait | Main | Now |
|---|---|---|
| await: checks.sh exits (every case) | fixed 60 / 30 / 120 s | base, then base x f (I: up to 3480 s) |
| hung: hang fake recorded | 30 s | 30 s, then 30 x f |
| gone: the fake's 3 processes ended | case base (10 s default) | base, then base x f |
| M3 flood stall | 30 s, passed silently | 30 s; on expiry notes the drain was not tested |
| Limits 15 s (T2 T3 I), 8 s (R1 R2 C1), I's 20-iteration queue | unchanged | unchanged |

Evidence:

- Default priority, no added load (host not idle, loads from other sessions):
  PASS at factor 1 in 24 s (1-minute load 17.65) and 23 s (14.97). Other runs:
  about 25 s (load 19) and about 29-30 s (load 17).
- Against `git show 8d87a2d6^:scripts/checks.sh`, main's and this self-test fail
  the same 16 cases (C1 C2 I M1 M2 P1 R1 R2 S1 S2 S3 S4 T2 T3 W1 W3). The 21
  case names are unchanged.
- Mutants L G P Q D K H fail exactly the spec's predicted case sets. Mutant N
  (checks.sh never exits) fails all 21 cases with "not stopped within". M3's
  flood wait has no failing mutant, by design: it notes instead of failing, so
  the failing set against 8d87a2d6^ does not change.
- Original false failure removed (injected): a 90 s delay in the fake's fail42
  mode fails P2 on main with "checks.sh not stopped within 60s". The new script
  (unit 1 ms, cap 3) extends to 180 s and passes. This shows the mechanism, not
  the shipped constants.
- Fast tier: `scripts/checks.sh <worktree> --quick` exit 0 (XCTest 3049 passed,
  45 skipped; Swift Testing 31 passed; self-test PASS).
- Code review approved. QA rejected against acceptance 1; the product owner
  accepted under outcome 3.

Saturated run (one run, sat1). A scratch script `.goal/measure.sh` (not
committed) started 8 `yes > /dev/null` (PRI 31) on 8 CPUs, waited 60 s, then ran
`taskpolicy -b sh scripts/test-checks-build-gate.sh` (self-test PRI 4).
1-minute load before 21.55 (other sessions were also loading the host). Peak
load 141. Wall 4223 s. rc 1. Slowdown factor 29 (the cap).

- In this run the waits of T3 R2 C1 C2 P1 M2 M3 W3 reached their base bound,
  extended and passed; a fixed bound would have failed there.
- No harness await or hung wait timed out.
- Failing lines:
  - T2: `processes still alive: 32882 at slowdown factor 29`
  - R1: `processes still alive: 331 at slowdown factor 29`
  - S1: `processes still alive: 35555 at slowdown factor 29`
  - I: `the queued build did not pass`, `a timeout was reported`,
    `xcodebuild ios had no wait mark`, `swift list-debug had no wait mark`
    (mac-debug hit the 15 s limit under test)
- sat2 and sat3 were not run.

Unverified:

- Three consecutive saturated passes (acceptance 1): not achieved.
- T2, R1, S1: a shim that delays only the watchdog's
  `ps -axo pid=,ppid=,pgid=` by 6 s (`KILL_PS_TIMEOUT_SECONDS` is 5) reproduces
  "processes still alive" in T2 and S1 on both main's and this self-test; this
  self-test passes both without the shim. That sat1 failed this way is
  inferred, not observed; R1 was not run with the shim. Follow-up:
  `kill-trees-slow-process-table`.
- Case I: the 15 s limit under test fired at factor 29. The root cause is not
  diagnosed. Follow-up: `checks-build-gate-selftest-saturated-pass`.
- Calibration: the saturated measurement (spec step 1) was aborted after
  10001 s, so the probe-tracking check and the limits-hold check were never
  shown, and unit 150 ms / cap 29 are not backed by data. It logged a T2 await
  of 2119 s, above 60 x 29 = 1740 s, so cap 29 may be too low at peak load.
- Default-priority wall time on an idle host: not measured.
- M3's drain was not tested in the saturated run (the flood did not finish
  within 30 s).
- Cost: a real failure now reports after base x f. On a lightly loaded host
  that can mean 120 s instead of 60 s; at factor 29, up to about 29 minutes per
  wait. A saturated merge gate can take about 70 minutes to fail.
