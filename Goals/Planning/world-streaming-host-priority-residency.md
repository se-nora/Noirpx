---
id: world-streaming-host-priority-residency
title: Drive streamed-run residency from the camera's chunk priorities
status: planning
priority: 44
complexity: 7
track: perf
depends: [world-streaming-host-integration]
blocked-by: []
areas: [sim-engine, host]
runner: claude
---

## Why
The streamed run keeps chunks resident by distance from a focus cell (radii
6/8/4, install cap 4). A 509-cell view lagging the character can reach chunk
distance 5, which is resident only when the install backlog is empty, so the
renderer can show the unloaded fill at the view edge for up to 6 ticks. The
priority overloads (`recenter`, `advance` and `stream` with `visible` and
`priorities`) load by what the camera sees and are covered by a proof and
benchmark, but no host calls them.

## Scope
Make `StreamedRun` (or its host) build the visible `ChunkRegion` from the
camera's `FixtureViewport` and a `ViewportTracker.update` over it grown by
`priorityKeepGap`, and call the priority overloads each tick, replacing the
focus-radius policy for the streamed run. Keep the character-before-tick order
and the transactional step. Settle where the viewport comes from (the host's
camera, which depends on drawable size) without making the core depend on
presentation: the region and the map stay plain inputs. Out of scope: changes
to `StreamedWorld`'s priority policy or constants.

## Acceptance
- Over a scripted descent and a gallery traverse at the supported camera
  sizes, every visible chunk is resident after every tick (no unloaded fill),
  which the focus policy cannot guarantee at distance 5.
- The replay claim is restated (it now depends on the viewport sequence) with
  a new golden and a cross-check entry in `scripts/replay-gate.sh`.
- Tick and publish times stay within the 8 ms tick budget on the development
  Mac (local, not device evidence), and resident chunks stay within the 19 × 19
  ceiling.
- Docs: `docs/interfaces/world-streaming.md` and PLAN.md describe the new
  policy and retire the visibility-margin limit.
