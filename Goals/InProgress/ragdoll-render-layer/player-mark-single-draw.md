---
id: player-mark-single-draw
title: One shared definition of the player block and hazard marks
status: inprogress
priority: 9
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [rendering]
runner: claude
group: ragdoll-render-layer
---

## Why

The flat player block and its hazard contrast marks are written three times: `MaterialPassCPU.swift` (used by the
app), `FixturePixels.rasterize` (MP4s and captures) and `FixturePixels.rasterizeFromRenderFrame` (parity tests).
One definition lets `ragdoll-witch-cutover` replace the block in one place and keep the marks (PLAN.md pillar 6).

## Scope

- One shared GamePresentation function replaces the three copies. Choosing the mark cells stays separate from
  drawing the block, so the block can be removed without touching the marks.
- Non-goals: any pixel change, any change to the Metal shader, drawing the witch.

## Acceptance

- `grep -rn e6e2b4 Sources` finds exactly one line.
- Each of the three paths gives the same bytes as before, including burning and toxic cases; a focused test
  covers the shared function.
- `FireOverlayTests`, `GamePresentationTests`, `RenderGraphTests` and `ParityTest` pass unmodified.
- Showcase scenario: exempt, pure refactor.
