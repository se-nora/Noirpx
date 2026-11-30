---
id: fix-input-paint-offset
title: Fix paint input landing at wrong world cell (camera position mismatch)
status: inprogress
priority: 5
track: noita
depends: []
blocked-by: []
areas: [rendering, platform, input]
group: rendering-pipeline-foundation
---

## Why

When the player drags the mouse to paint material, the material is drawn at a different world cell than where the mouse cursor appears on screen. This is the same class of bug as the lighting fix (fix-release-rendering-black-screen): the input→cell conversion and the render path use different camera positions.

- **Render path** (`MetalRenderer.draw`): uses `gameModel.cameraState.currentPosition` (interpolated `Float` camera, rounded to `Int` for the viewport center)
- **Input path** (`InputMetalView_macOS.cell(atX:y:)`): uses `gameModel.character?.cameraCenter` (raw integer character position from simulation, NOT the interpolated camera)

When the camera is smoothly interpolating (during movement or after spawn), these two positions differ by up to ~1 cell, causing the paint to land offset from the cursor.

## Scope

- `AppleHost/InputMetalView_macOS.swift` — `cameraCenter` should use the same camera state as `MetalRenderer.draw`
- `AppleHost/InputMetalView_iOS.swift` — same fix for iOS
- `AppleHost/InputMetalView.swift` — protocol if needed
- `AppleHost/HostView.swift` — pass the correct camera center to the input view
- `AppleHost/GameModel.swift` — expose `cameraState.currentPosition` for input use

Do NOT change simulation, rendering, or FixtureViewport semantics.

## Acceptance

- Paint drag lands material exactly under the mouse cursor (verified visually in Release build)
- Camera interpolation no longer causes paint offset
- Headless capture still works (no regression)
- Build passes in Release
- `goalq validate` exits 0
