---
id: checks-build-gate-selftest-saturated-residual
title: Keep the build gate self-test's limits from firing on healthy steps under load
status: planning
priority: 6
track: infra
depends: [checks-build-gate-selftest-saturated-runs]
blocked-by: []
areas: [tests-infra]
group: checks-build-gate-selftest-saturated-pass
runner: claude
complexity: 6
---

## Why

A full saturated run of `scripts/test-checks-build-gate.sh` (8 `yes` on 8 CPUs,
`taskpolicy -b`, peak load 80) failed 7 of 21 cases. In T2, T3, R1, R2 and C1
the case's 15 s or 8 s limit under test fired on a healthy earlier step, or
before the hang stand-in had recorded its processes, so the staged hang was
never observed. A later run passed at peak load 28 only.

## Scope

- Make each hanging case apply its short limit to the step it stages a hang in,
  or start the limit only once the stand-in is ready. Limits under test and
  queue lengths are not raised for the step under test.
- Check M3: in that run its flood did not finish within 30 s, so the drain was
  not tested.
- Check C2: in that run the harness's own cap for its 60 s wait was too low. The
  cap of 45 that replaced it has not been run at that load.
- Add the `tooling` area if the fix touches `scripts/checks.sh`.
- Out of scope: the surviving process in S1
  (`kill-trees-fallback-survivor`).
- The umbrella goal `checks-build-gate-selftest-saturated-pass` should depend on
  this goal, so it cannot close while the self-test fails under saturation.

## Acceptance

- First, a deterministic reproduction without saturation: a healthy earlier step,
  and the hang stand-in's start-up, each delayed past the limit under test, fail
  today and pass with the fix.
- Then, as the final check, three consecutive saturated full passes with a
  recorded peak load.
- At default priority the case names are unchanged and the failing set against
  `git show 8d87a2d6^:scripts/checks.sh` is unchanged.
