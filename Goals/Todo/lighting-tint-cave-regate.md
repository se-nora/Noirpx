---
id: lighting-tint-cave-regate
title: The tinted lighting kernel's cave cost is gated in one timing cluster
status: todo
priority: 30
complexity: 4
epic: performance
depends: [lighting-cave-gpu-timing-bimodality]
blocked-by: []
areas: [rendering]
group: ""
runner: claude
---

## Why

`light-material-tint` shipped with the cave GPU kernel p50 at +26.3% against a
25% limit, measured inside bimodal cave timings that could not be read.

## Scope

With the per-sample, cluster-aware benchmark from
`lighting-cave-gpu-timing-bimodality`, compare the `r32Float` depth-mask kernel
(commit 6b64d6fd, test-only copy) against the shipping `rgba16Float` tinted
kernel in the same run and cluster. If the rise exceeds 25%, optimise the
tinted kernel without changing CPU/Metal output.

## Acceptance

- PLAN.md "Lighting pass baseline (material tint)" records both kernels in ms,
  and the difference in %.
- The rise is at most 25%, or the goal ends BLOCKED with the figure and the
  optimisations tried.
- `LightTranslucentFilteringTests` pass (CPU/Metal gap at most 2/255, untinted
  byte identity).
- The lava kernel p50 is not more than 5% above the 15.55 ms median.

## Result
