---
id: capture-comparison-option-errors
title: Reject unparseable CaptureComparison --ref option values
status: planning
priority: 60
complexity: 2
track: infra
depends: [capture-comparison-ref-mode]
blocked-by: []
areas: [capture-tools]
runner: claude
---

## Why

On the `--ref` path of `CaptureComparison`, which makes the merge report's world
video, an unparseable `--seed`, `--ticks`, `--width`, `--height` or
`--world-type` value silently falls back to a default.

## Scope

- Make each such value print usage and exit 1.

## Acceptance

- To be written at refinement.
