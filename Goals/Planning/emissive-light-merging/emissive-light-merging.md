---
id: emissive-light-merging
title: Merge connected emitter cells into fewer area lights
status: planning
priority: 35
complexity: 6
track: perf
depends: [lighting-tile-light-culling, emissive-light-merging-spike]
blocked-by: [nora-decision-emissive-merge-visual-tolerance]
areas: [rendering]
group: emissive-light-merging
runner: claude
---

## Why

Each emitting cell is its own light. Per-tile culling is shipped and the dense
lava scene of PLAN.md "Lighting pass baseline" (2,897 lights) still takes
13.96 ms of GPU lighting at p50 against the 8.3 ms target; the exact levers
measured by `lighting-lava-ray-cost` do not close the gap. Merging connected
emitter cells into fewer lights is the remaining lever (PLAN.md pillar 7,
scale and performance).

## Scope

### Waiting for the project owner

Merging is lossy: it changes the light map, so it changes the picture. Which
change is acceptable is the project owner's call and cannot be derived from
the principles. `emissive-light-merging-spike` produces the evidence (GPU
time, light-map difference and side-by-side pictures per merge variant) and
records it in PLAN.md.

Exact question, to be answered once the spike has merged:

- **M1, merge variant.** Looking at the spike's pictures and its table: which
  variant ships? a) the variant the spike recommends, b) another named variant
  from its table, c) none; the lava scene stays above the lighting target and
  this goal is dropped.

Without an answer the refinement pass leaves this goal blocked; it does not
pick a variant on its own.

### Design once answered

- The chosen reduction step becomes the one light-list path between emitter
  collection and the lighting pass, shared by the CPU path and the Metal
  kernel input, so both stay in parity.
- Deterministic: a function of the visible cells only.
- Golden digests of scenes with emitters are re-recorded once, with the
  measured difference stated; scenes without emitters stay byte-identical.

Non-goals: emitter intensity or radius tuning, the self-light floor of
`emissive-self-light-readability`, kernel changes.

## Acceptance

- To be specified at refinement after M1. Expected shape: lava-scene GPU
  lighting p50 at or below 8.3 ms in the `LightingBenchmarkTests` harness,
  measured before and after in one session; light-map difference against
  per-cell lights within the bounds of the accepted variant, pinned by a
  test; CPU and Metal parity tests pass; a showcase scenario with a lava pool
  and a one-cell stream shows the result.

## Result
