---
id: camera-shake-visible
title: Camera shake that can actually be seen
status: todo
priority: 37
complexity: 5
epic: graphics
depends: [rendering-pipeline-foundation]
blocked-by: []
areas: [rendering, sim-engine]
runner: claude
---

## Why

Shake is wired but practically invisible: only explosions emit camera events (nothing emits
`creatureImpact` or `playerHit`), trauma is zero unless the character is inside the blast radius,
and a spell-sized offset of about 0.02 cell is erased by rounding to whole cells. Also, an event
for a tick older than the newest one already drawn is dropped (`CameraController.advance` with
`GameModel.handleBundlePublished` enqueueing asynchronously).

## Scope

- Emit camera events for a creature impact and a player hit from published state.
- Tune falloff and magnitude so each event moves the view at least one cell and then decays.
- Deliver events that arrive one tick late instead of dropping them.
- Presentation only: no change to simulation results, saves or fingerprints.
- Tidy in `AppleHost/MetalRenderer.swift` while there: `lastDeliveredFrameTick` is written but
  never read, and the run-seed comment near the camera update is inaccurate.

Out of scope: zoom effects (camera-zoom-effects), sub-cell scrolling (camera-subpixel-follow).

## Acceptance

- A test drives a spell blast near the character, a creature impact and a player hit; each moves
  the rounded camera center at least one cell and returns to the target within one second.
- A blast far outside the view does not shake.
- A test delivers an event for the previous tick after the newer frame was drawn and it is applied
  exactly once.
- A showcase scenario or capture shows the shake; `scripts/checks.sh <worktree> --full` passes.

## Result
