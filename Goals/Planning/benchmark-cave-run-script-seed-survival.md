---
id: benchmark-cave-run-script-seed-survival
title: Make the cave_run benchmark input script seed-robust or declare supported seeds
status: planning
priority: 60
track: test
depends: [snapshot-incremental-6-perf-tests]
blocked-by: []
areas: [tests-infra]
---

## Why

`CaveRunScene`'s scripted 600-tick input was written for seed 42. With seed
999, the character dies at tick 152, so the slow-tier incremental gates can
use only cave seeds 42 and 123. Wider seed coverage would make the cave
benchmark gates more representative.

## Scope

- Either make the script robust, for example by stopping at hazards or idling
  when not `.playing` is imminent, or record the supported seed list in
  `Scene.swift` with a test that pins it.
- `--digest` output for the default seed must stay byte-identical. If the
  script for seed 42 changes, record the new golden digest deliberately.

## Acceptance

- At least three cave seeds survive 1000 ticks under the script, and the
  slow-tier precision test covers them.
- If the default-seed digest changes, the change is deliberate and recorded.

## Result

Written at delivery.
