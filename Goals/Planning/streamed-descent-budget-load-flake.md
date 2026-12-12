---
id: streamed-descent-budget-load-flake
title: The streamed-descent P95 tick budgets hold on a busy machine
status: planning
priority: 30
track: tooling
depends: []
blocked-by: []
areas: [tests-infra]
---

## Why

`StreamedWorldSlowTests.testFullDescentMeetsCeilingsAndTickBudget` and
`StreamedWorldPrioritySlowTests.testFullPriorityDescentPasses` both failed with
`["P95"]` in one delivery gate of `world-streaming-run-hud-map` (2026-12-12,
load average near 49), on a branch that changes nothing in `SimulationCore`.
P95 was 18138 us, with the first tenth of the run at 58324 us and the last
tenth at 1704 us. The same code passed the slow tier in an earlier gate run.
A wall-clock budget that fails with machine load costs a whole checks run.

## Scope

Keep the budget meaningful while making its verdict independent of what else
the machine runs. Unproven lead: the slow samples sit at the start of the run.

## Acceptance

1. The failure is reproduced on demand under a documented load.
2. With that load in place both tests pass, and a deliberate tick-cost
   regression still fails them.
