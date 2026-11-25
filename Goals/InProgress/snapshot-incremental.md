---
id: snapshot-incremental
title: Publish and upload only changed chunks
status: inprogress
priority: 9
track: perf
depends: [sim-dirty-rects]
blocked-by: []
areas: [sim-engine, renderer]
---

## Why
Every tick publishes a full world snapshot, and the renderer rebuilds the whole viewport texture every frame, regardless of what changed.

## Scope
Share unchanged chunk storage between snapshots (copy-on-write) and expose per-chunk revisions; the renderer keeps per-chunk pixel data and updates only chunks whose revision changed, while still handling skipped revisions, chunk removal, and full resync as documented. The renderer also reuses its `MTLTexture`s and uploads only dirty regions instead of allocating two textures and uploading two full frames per draw, which the 0.76.4 profile showed happening on every frame.

## Acceptance
- Benchmark: snapshot publish and rasterization cost in the idle scene drop by at least 80%; dense scenes do not regress. - Snapshot ownership tests cover skipped revisions and chunk removal.
