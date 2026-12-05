# Handoff: main-menu-title-screen Code Review Fixes

## Summary
Fixed all 7 findings from code review. All verification passes.

## What Was Fixed

### BLOCKING
- **GameModelTitleScreenTests.swift**: Fixed API usage (`SaveStore.setSharedForTesting()`, `updateViewport(columns:rows:)`), added to AppleHostTests target in project.pbxproj

### MAJOR
- **MetalRenderer.drawHUDOnly**: Applied `nearestNeighborScale()` to HUD raster (matching world path), added texture caching (`hudTexture`), latched `lastViewportColumns/Rows`, guarded force unwrap
- **MetalRenderer.hitTest**: Removed double-scaling (`contentsScale` multiplication); transform is `listX = x * list.width / view.bounds.width`

### MINOR
- **HUDLayout.swift:884**: Continue metadata now uses most-recent-by-saveDate slot (matches `.titleContinue` logic)
- **MetalRenderer.drawHUDOnly**: Texture caching and viewport field latching in HUD-only path

### NIT
- **Spec §8 rollback list**: Updated to 11 modified + 1 new test file
- **Force unwrap guard**: `if let base = bytes.baseAddress` in drawHUDOnly

## Verification Results
| Command | Result |
|---------|--------|
| `swift test -c release --scratch-path .build` | ✅ 1429 tests pass |
| `scripts/checks.sh . --quick` | ✅ PASS (53s) |
| Xcode Debug build | ✅ PASS |
| Xcode Release build | ✅ PASS |
| `xcodebuild test -only-testing:AppleHostTests` | ✅ 133 tests pass |
| `xcodebuild test -only-testing:AppleHostTests/GameModelTitleScreenTests` | ✅ 9 tests pass |
| `xcodebuild test -only-testing:AppleHostTests/MetalRendererScalingTests` | ✅ 2 tests pass |

## New Tests
- `AppleHostTests/GameModelTitleScreenTests.swift` (9 tests)
- `AppleHostTests/ChunkAtlasTests.swift::MetalRendererScalingTests` (2 tests)

## Files Changed
**Modified (15):**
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

**Added (1):**
- AppleHostTests/GameModelTitleScreenTests.swift

## Ready for Integration
All criteria met. Ready for PO acceptance and merge.