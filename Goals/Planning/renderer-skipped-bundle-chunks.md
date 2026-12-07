---
id: renderer-skipped-bundle-chunks
title: Keep chunk changes from snapshot bundles the renderer skips
status: planning
priority: 3
track: infra
depends: []
blocked-by: []
areas: [renderer]
---

## Why

In normal play the renderer applies only the latest published bundle
(`ChunkAtlas.update` in the incremental branch of `MetalRenderer`), so the
dirty chunks of bundles the worker published in between (several ticks per
frame, catch-up steps) may never reach the atlas, leaving stale terrain on
screen. Found during sandbox-in-app-mode, whose playback avoids it by
re-uploading every visible chunk when the tick changes (`AtlasAction
.refreshVisible`). Not the same as `snapshot-dirty-precision` (spurious dirty
chunks).

## Scope

Confirm with a test whether a chunk changed only in a skipped bundle is lost.
If so, either accumulate dirty chunk positions across bundles until the
renderer consumes them, or full-resync the visible chunks when the tick
advances by more than 1. Measure the cost of the chosen fix.

## Acceptance

To be written at refinement. Starting point: a test publishes N > 1 bundles
between renderer reads and asserts the atlas matches a full snapshot of the
latest world.

## Result
