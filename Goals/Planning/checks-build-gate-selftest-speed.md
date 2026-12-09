---
id: checks-build-gate-selftest-speed
title: Cut the checks build gate self-test runtime
status: planning
priority: 5
track: infra
depends: [checks-build-hang-guard]
areas: [tests-infra]
---

## Why

`scripts/test-checks-build-gate.sh` adds about 80 s to every `checks.sh` mode
(about a third of a `--quick` run) and depends on wall-clock bounds, a flake risk
on a host running at background priority.

## Scope

Shorten the self-test without losing a case: run independent cases (T2, T3, and
S1-S3 on separate copies) in parallel, and/or lower the test limits and queue
length while keeping the queue longer than the limit. Keep every assertion.

## Acceptance

- Every existing case and assertion still runs (same assertion count before and
  after, listed in the report).
- `sh scripts/test-checks-build-gate.sh` takes at most 35 s and passes three
  times in a row while another build saturates the CPU.
- A run against the `checks.sh` from before `checks-build-hang-guard` still fails
  on the same cases.
