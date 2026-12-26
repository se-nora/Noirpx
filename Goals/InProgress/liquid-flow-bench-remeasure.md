---
id: liquid-flow-bench-remeasure
title: Re-measure phased P50 after the liquid flow field with alternating runs
status: inprogress
priority: 30
complexity: 2
track: perf
depends: []
blocked-by: []
areas: [perf, tests-infra]
runner: claude
---

## Why

`liquid-chunk-flow-field` landed with its "phased P50 within 5% of main" criterion unproven. One before/after pair showed sand_avalanche with 2 workers +5.9% and fire_oil_burn with 2 workers +9.5%, while other cells in the same run were up to 37% faster and instruction counts moved only +0.3%. The performance budget (PLAN.md pillar 7) needs a measurement that separates real cost from scheduler noise.

## Scope

Measurement only. Build `SimBenchmark` in Release at the commit before the flow-field merge and at the merge commit. Run `SimBenchmark --phased` on both binaries alternately (A B A B ...), at least 5 runs each, on a quiet machine: the local runner's background priority adds noise, so run it with no other heavy job. Report the median P50 per scene, mode and worker count for both binaries. No code changes.

If a cell regresses by more than 5% beyond the run-to-run spread, file a fix goal (area `sim-engine`) naming the cell; do not fix it here.

## Acceptance

- [ ] `## Result` holds a table of scene x worker count (1/2/4 and scan) with the median P50 before and after, the percent change, and the min-max spread per side.
- [ ] Each phased cell is within 5% of before, or has a filed fix goal id naming that cell.
- [ ] Instruction counts before and after are listed beside the wall times.
- [ ] The exact build and run commands are in the Result.

## Result

Written at delivery.
