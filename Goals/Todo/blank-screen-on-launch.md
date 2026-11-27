---
id: blank-screen-on-launch
title: Fix blank screen on launch (no initial run auto-started)
priority: 5
track: noita
depends: []
blocked-by: []
areas: [sim-engine, rendering]
spec-version: 1
---

## Problem

After the `render-frame-contract` merge (2079b47), the app launches but shows a completely black screen — only the HUD and material info text are visible. The world rendering is empty because no `CaveRun` is started automatically on launch.

## Root Cause

`GameModel.start()` (called from `HostView` via `onAppear` or similar) was removed or never wired in the new `SimulationWorker` architecture. The `SimulationWorker.start()` is never called, so:
- No `CaveRun` exists
- `currentBundle` returns `nil` (front buffer is `.empty`)
- `MetalRenderer.draw()` early-returns at line 83 because `bundle.renderFrame` is nil
- Nothing is rasterized → black screen

## Acceptance Criteria

- [ ] App launches → world visible immediately (no black screen)
- [ ] Pressing `R` restarts the run (same seed)
- [ ] Pressing `N` starts a new run (new seed)
- [ ] HUD shows correct tick, depth, gold, position
- [ ] Creatures spawn and are visible
- [ ] All existing tests pass

## Implementation Notes

Likely fix: Call `simulationWorker.start()` in `GameModel.init()` or from `HostView` on appear. Ensure the worker thread begins ticking and publishes the first `SnapshotBundle` with a valid `renderFrame`.

Check `HostView` for `onAppear` / `task` that should start the worker, and `GameModel` for where `start()` was previously called.