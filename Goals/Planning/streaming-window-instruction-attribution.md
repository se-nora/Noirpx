---
id: streaming-window-instruction-attribution
title: Explain the two-worker instruction growth inside the tick window
status: planning
priority: 48
complexity: 3
track: infra
depends: [streamed-band-pocket-density]
blocked-by: []
areas: [tests-infra]
runner: claude
---

## Why

With two workers the tick window retires up to 3.9% more instructions than with
one, so `testWorkerInstructionsAreCreditedInsideTheirTick` was loosened to 106%.
Dispatch cost is suspected but not isolated.

## Scope

Isolate the growth, then set the test bound from the measurement.

Also explain the `--streaming-priority` cache hit rate variation (38.6% to 99.6%
across runs, cause unknown), including whether the denser chunks of terrain
version 4 lower it.

## Acceptance

- The cause of the cache hit rate variation is stated with paired figures.

- A dispatch-only control and at least ten paired runs at two load levels are
  recorded.
- The upper bound is justified by the measured spread, or returned to 3%.
- A check that deliberately misattributes work fails the test.

## Result

Written at delivery.
