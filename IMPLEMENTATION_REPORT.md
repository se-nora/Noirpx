# Code Review Fixes - Implementation Report

## Summary
Fixed all 7 findings from code review for the main-menu-title-screen goal.

## Changes Made

### BLOCKING: GameModelTitleScreenTests.swift
- Fixed API usage: `SaveStore.setSharedForTesting()` injection instead of `model.saveStore` (GameModel uses `SaveStore.effectiveShared`)
- Changed `setViewport((columns:rows:))` to `updateViewport(columns:rows:)` (correct GameModel API)
- Added to AppleHostTests target in project.pbxproj (PBXBuildFile + PBXFileReference + group membership)

### MAJOR: MetalRenderer.drawHUDOnly stride bug
- Applied `Self.nearestNeighborScale()` to HUD raster before texture upload (matching world render path at lines 621-627)
- Added texture caching: `hudTexture` reused across frames, recreated only on viewport size change
- Latch `lastViewportColumns/Rows` in HUD-only path to prevent unnecessary GameUI rebuilds
- Guarded `bytes.baseAddress!` force unwrap with `if let base = bytes.baseAddress`

### MAJOR: MetalRenderer.hitTest double-scaling
- Removed `contentsScale` multiplication: `listX = Int(Double(x) * scaleX)` (was `listX = Int(Double(x) * scaleX * backingScale)`)
- `scaleX = list.width / view.bounds.width` already maps points→list pixels; backing scale cancels out
- Added comment explaining the coordinate transform

### MINOR: HUDLayout Continue metadata slot selection
- Changed `state.saveSlots.first` to `state.saveSlots.max(by: { saveDate, tiebreak slotIndex })`
- Matches `.titleContinue` dispatch logic in GameModel

### MINOR: MetalRenderer texture caching & viewport latching
- `hudTexture` cached as instance property, recreated only when viewport size changes
- Material/light textures created fresh each frame (cleared anyway)
- `lastViewportColumns/Rows` updated in HUD-only path

### NIT: Spec §8 rollback list
- Updated to 11 modified + 1 new test file (GameModelTitleScreenTests.swift)

### NIT: Force unwrap guard in drawHUDOnly
- Replaced `bytes.baseAddress!` with safe `if let base = bytes.baseAddress`

## Verification Results

| Check | Result |
|-------|--------|
| `swift test -c release --scratch-path .build` | ✅ PASS (1429 tests) |
| `scripts/checks.sh . --quick` | ✅ PASS (53s total) |
| Xcode Debug build | ✅ PASS |
| Xcode Release build | ✅ PASS |
| `xcodebuild test -only-testing:AppleHostTests` | ✅ PASS (133 tests) |
| `xcodebuild test -only-testing:AppleHostTests/GameModelTitleScreenTests` | ✅ PASS (9 tests) |
| `xcodebuild test -only-testing:AppleHostTests/MetalRendererScalingTests` | ✅ PASS (2 tests) |

## New Tests Added
- `AppleHostTests/GameModelTitleScreenTests.swift` - 9 tests for title screen behavior
- `AppleHostTests/ChunkAtlasTests.swift::MetalRendererScalingTests` - 2 tests for nearestNeighborScale and hitTest view-to-list transform

## Files Modified (15)
- AppleHost/GameModel.swift
- AppleHost/HostView.swift
- AppleHost/InputMetalView.swift
- AppleHost/InputMetalView_iOS.swift
- AppleHost/InputMetalView_macOS.swift
- AppleHost/MetalRenderer.swift
- AppleHost/MetalSurface.swift
- AppleHost/SimulationWorker.swift
- AppleHostTests/ChunkAtlasTests.swift
- Noirpx.xcodeproj/project.pbxproj
- Package.swift
- Sources/GamePersistence/SaveStore.swift
- Sources/GamePresentation/DisplayListState.swift
- Sources/GamePresentation/GameUI.swift
- Sources/GamePresentation/HUDLayout.swift

## Files Added (1)
- AppleHostTests/GameModelTitleScreenTests.swift