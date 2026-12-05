---
id: renderer-atlas-effective-incremental
title: Make the Metal chunk atlas actually replace full rasterization
status: planning
priority: 35
track: perf
depends: [snapshot-incremental-5-renderer-atlas]
blocked-by: []
areas: [renderer]
---

## Why

Incremental snapshots should cut render cost to what changed. Reading the code
(not measured, not observed in the running app) suggests the chunk atlas has no
visible effect: `MetalRenderer.draw` builds a base image from the atlas, then
copies every opaque pixel of render-graph layer 1 over it. `MaterialPassCPU`
rasterizes that layer from the full snapshot on an opaque background, so it
covers the whole base.

Two gaps would show once the atlas is what reaches the screen:

- The renderer resyncs only when `bundle.tick` goes backwards. The double buffer
  keeps only the newest bundle, so after a skipped tick the dirty chunks of that
  tick are never uploaded. `WorldMap.update` already rebuilds on a tick gap.
- A full resync rasterizes only visible chunks, so a chunk that scrolls into
  view without being dirty may have no atlas entry.

## Scope

- Confirm the three findings above with a test or a capture.
- Render materials from the atlas without the second full rasterization, with
  correct handling of skipped ticks and newly visible chunks. Character, hazard
  marks and overlays still draw.
- Files: `AppleHost/MetalRenderer.swift`, `AppleHost/ChunkAtlas.swift`,
  `Sources/GamePresentation/` material pass.

## Acceptance

- A draft for the refinement pass: image parity with full rasterization,
  including after skipped ticks and camera movement, and a local Release draw
  timing before and after.

## Result

Written at delivery.
