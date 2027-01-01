---
id: save-resume-test-cost
title: Make the Cave Run resume test cheaper
status: todo
priority: 45
epic: testing
depends: [beacon-run-removal]
areas: [tests-infra]
runner: claude
complexity: 4
---

## Why

Every merge runs `SaveResumeTests.testResumeMatchesWithAndWithoutActiveChunks`, which took 107 s and 157 s in two
recorded runs on a loaded Mac. PLAN.md asks for focused tests that stay cheap enough to run on every delivery.

## Scope

Measure where the time goes in that test, then cut repeated work, for example fewer full digest comparisons or shared
walk-up ticks. Check whether `testFullRunResumeDeterministic` (62 s in the same records) repeats one of its cases. Tests
only; no change under `Sources`.

## Acceptance

- Resume equality against an unsaved control is still asserted with nil and non-nil active chunks, at tick zero, after a
  walk and mid-fall.
- A deliberate break of one restored field makes the cheaper test fail; `## Result` names the break and the failing
  assertion.
- `## Result` gives the test's time before and after, measured back to back on the same machine, with the new time at
  most half the old, or says why that is not possible.
- `scripts/checks.sh <worktree> --quick` exits 0.
