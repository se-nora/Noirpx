---
id: camera-title-bar-clearance
title: Keep the character visible below the title bar at the world's top edge
status: inprogress
priority: 28
track: noita
depends: []
blocked-by: []
areas: [renderer, app-host]
runner: claude
complexity: 4
---

## Why

Seen at 0.231.0 (macOS), New Run, seed 1: the character spawns about one cell
below the window title bar, and one jump (`w`) hides most of the body behind
it. The top of the spawn chamber is never visible.

Root cause: the world is drawn edge to edge under the title bar
(`HostView` `.ignoresSafeArea()`), and the camera clamp in `FixtureViewport`
(applied in `AppleHost/MetalRenderer.swift`) keeps the view inside the world
bounds without counting the safe-area inset. At the world's top edge, the
first rows of the world are therefore always covered. Away from the edges the
character is centered and unaffected. The same applies to an iOS status bar
or notch.

Not part of this defect: the view staying still while the character walks near
the left or top edge, and the character appearing in the top-left corner. That
is the intended world-bounds clamp (PLAN.md, camera bounds) combined with a
spawn at the leftmost open cell.

## Scope

- The camera accounts for the safe-area inset, so the world's top row can be
  seen below it (for example by letting the view extend above the world by the
  inset, or by drawing the world inside the safe area). Record the choice in
  PLAN.md.
- Aim and paint mapping from pointer to world cell stays consistent with what
  is drawn.
- The simulation is unchanged, including the streamed run's focus clamp;
  seeded replays stay identical.
- Tests for the viewport with non-zero insets at the top edge and in the
  middle of the world, and for the pointer-to-cell round trip.

## Acceptance

- Release macOS build, New Run, seed 1: screenshots at spawn and during a held
  jump show the whole character below the title bar.
- A screenshot with the character far from every world edge shows it centered
  as before.
- Painting at a clicked point lands under the cursor at the top edge
  (screenshot).
- Cave Run and the streamed run (`-noirpx.settings.debug.streamedRun`) both
  covered.
- Showcase: scenarios use a fixed camera without window chrome; unless one can
  show the inset, state that in `## Result` and give the screenshot paths as
  QA evidence.
