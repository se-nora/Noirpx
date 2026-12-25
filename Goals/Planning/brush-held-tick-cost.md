---
id: brush-held-tick-cost
title: Measure worker tick cost while a material brush is held
status: planning
priority: 40
complexity: 3
track: perf
depends: [remove-inputpayload-shim]
blocked-by: []
areas: [simulation-worker]
runner: claude
---

## Why

One headless Release session in `remove-inputpayload-shim` read a worker tick
p95 of about 13 ms before the brush was pressed, about 40 ms in the next
reading and about 24 ms in the last. A 60 Hz tick has 16.7 ms. One session on
one branch shows neither that the cost is stable nor what causes it.

## Scope

- Repeat the measurement in Release on a quiet machine: a cave run with a
  material brush held and dragged, several samples per arm.
- Compare `main` with the commit before the `remove-inputpayload-shim` merge,
  using the same input script on both.
- Attribute the time (brush application, simulation of the painted cells,
  publish) before proposing a change.
- Out of scope: changing brush behaviour.

## Acceptance

- The tick times with and without the held brush are recorded for both arms,
  with sample counts and machine load.
- Either the cost is within the 60 Hz tick budget, or the dominant cost is
  named and a fix or a follow-up goal exists.
