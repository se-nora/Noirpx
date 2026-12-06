---
id: perf-phased-device-measure
title: Measure phased-schedule tick cost on a physical iPhone
status: inprogress
priority: 50
complexity: 3
track: perf
depends: [host-phased-schedule]
blocked-by: [nora-physical-iphone-run]
areas: [tooling]
---

## Why
All phased-schedule speedup evidence is from a local Mac. iPhone core counts, efficiency cores and thermal throttling may change the right worker count and whether the gain holds. Routine validation excludes device runs, so Nora has to run it on a physical iPhone.

## Scope
Release build on device; scan vs phased with 1, 2 and 4 workers on the dense and cave scenes; record P50/P95 and the thermal state.

## Acceptance
- A device-labelled P50/P95 table in PLAN.md "Performance".
- The host worker count chosen in host-phased-schedule is confirmed or changed, with the reason.
