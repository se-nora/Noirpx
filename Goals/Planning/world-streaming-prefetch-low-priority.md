---
id: world-streaming-prefetch-low-priority
title: Prefetch low-priority chunks the camera is approaching
status: planning
priority: 24
track: perf
depends: [on-demand-chunk-loading]
blocked-by: []
areas: [streaming]
---

## Why
Priority-driven residency (`on-demand-chunk-loading`) installs only
`.critical` and `.high` chunks (gap 4 to the visible range) under an install
cap of 8 per tick; `.low` and `.frozen` chunks never load by themselves.
Faster cameras, smaller phone views or a lower cap could leave a visible
hole, so motion-aware prefetch of `.low` chunks in the direction of travel
may be needed.

## Scope
Only if a measured case shows a visible hole or a too-short install backlog
margin: prefetch `.low` chunks ahead of the camera's motion (the tracker's
motion state) under the existing ceilings, without changing the
critical/high install order or the keep-gap hysteresis. Out of scope: host
wiring (`world-streaming-host-integration`).

## Acceptance
- A benchmark or test reproduces the hole (or the backlog margin) before the
  change and shows it closed after it, at the declared camera speed.
- `SimBenchmark --streaming-priority` still passes with
  `MISSING_VISIBLE_TICKS=0`, within the ceilings and RSS limit.
- Priority replay digests stay deterministic for the same input sequence.

## Result

Written at delivery: merge summary and unverified dimensions.
