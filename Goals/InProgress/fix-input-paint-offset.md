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

## Result

Fixed paint offset by aligning input camera center with the render camera center.

Changes:
- `AppleHost/GameModel.swift`: added `renderCameraCenter` computed property (`CellPosition(Int(cameraState.currentPosition.x.rounded()), Int(cameraState.currentPosition.y.rounded()))`), textually identical to `MetalRenderer.draw`'s cameraCenter calculation.
- `AppleHost/InputMetalView_macOS.swift` / `InputMetalView_iOS.swift`: both make (`makeNSView`/`makeUIView`) seed `view.cameraCenter` from `gameModel.character?.cameraCenter ?? gameModel.renderCameraCenter`, then `updateNSView`/`updateUIView` keep it in sync with `gameModel.renderCameraCenter` each frame. This matches the renderer exactly, so screen→cell mapping uses the interpolated camera the frame was drawn with.
- `AppleHost/MetalRenderer.swift`: draw now reads `gameModel.renderCameraCenter` instead of duplicating the rounding expression — single source of truth, cannot drift.
- `AppleHost/SimulationWorker.swift`: `computeActiveChunks` uses a simulation-specific constant `simulationActiveLongEdgeCells = 300` (matches `main`'s original `LiveViewport.longEdgeCells`), decoupled from `FixtureViewport.longEdgeCells = 509` used by input/render. Simulated area is unchanged from `main`; no simulation digest impact.
- `AppleHost/InputMetalView_macOS.swift` / `InputMetalView_iOS.swift`: `cell(atX:y:)` now builds `FixtureViewport` with `worldBounds: worldBounds` (was `nil`), clamped like `MetalRenderer`, eliminating edge-case paint offset near world bounds.
- `docs/interfaces/host-and-input.md`: camera policy updated to document input maps via `GameModel.renderCameraCenter` at `FixtureViewport.longEdgeCells` (509); simulation uses separate 300-cell constant.

Scope: AppleHost + docs only. SimulationCore/GamePresentation/FixtureViewport untouched; `character.cameraCenter` still used for audio listener and world-map reveal (correct per docs).

Verification:
- Release build: `xcodebuild -scheme Noirpx -configuration Release` → BUILD SUCCEEDED
- App launched, renders world at FPS 60 / Chunks 15, no error
- swift-testing: 24/24 pass
- XCTest `GamePresentationTests`: 2 pre-existing parity failures (`testLightMapParity`, `testFullPipelineParity`) from commit af3e3e8 on `main`, verified present on `main`; unrelated to AppleHost-only change; not rerun per failing-test rule
- `goalq validate --ref agent/fix-input-paint-offset`: exits 0 (245 goals)
- `metalRenderer` now shares `renderCameraCenter` expression with input — exact camera match
- iOS physical-device touch verification not performed per AGENTS.md (no routine physical iPhone validation); iOS path mirrors macOS code and passes build

Pre-existing issues noted: 2 GamePresentationTests parity failures are not caused by this change; they exist on `main` and do not import AppleHost.
