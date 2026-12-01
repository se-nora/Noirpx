---
id: loading-screen-progress
title: Loading screen with progress for world generation and resource loading
status: inprogress
priority: 9
track: noita
depends: []
blocked-by: []
areas: [rendering, sim-engine, ui]
---

## Why

Currently the app launches directly into the game world (or a black screen if initialization fails). There is no feedback while the simulation performs expensive startup work:
- Cave world generation (256 × 128 cells, structure placement, material distribution)
- Creature spawn pack placement and pathfinding setup
- Audio asset loading and engine warmup
- Material atlas texture upload
- Shader compilation (Metal pipeline state creation)

On slower devices or complex seeds this can take several seconds with no indication the app is working. A loading screen gives the user confidence the app hasn't frozen and communicates what stage is in progress.

## Scope

**Loading screen UI** (`AppleHost/LoadingView.swift` new, integrated in `HostView`):
- Full-screen overlay shown before the first `SnapshotBundle` is published
- Centered, single-line status text: "Generating world…" / "Placing creatures…" / "Loading audio…" / "Compiling shaders…"
- If a stage has sub-stages, show them as additional lines below (smaller font)
- If a stage reports progress, show `Current / Total (X%)` format, e.g.:
  ```
  Generating cave structure…
  Chunk 1,234 / 5,678 (21%)
  ```
- Clean, minimal appearance: dark semi-transparent background, white text, no animation beyond text updates
- Dismissed automatically when `GameModel` receives first valid `renderFrame` (or `currentBundle` non-nil)

**Progress reporting infrastructure** (lightweight, no new dependencies):
- Add `LoadingProgress` struct or publisher in `GameModel` (or `SimulationWorker`)
- Stages emit `(stage: String, substage: String?, current: Int?, total: Int?)` updates
- Stages to instrument:
  1. `CaveRun` initialization (world gen) — can report chunk progress
  2. Creature spawn pack placement — can report pack index / total
  3. Audio engine start / asset load — can report asset count
  4. Material atlas texture creation — fast, may skip progress
  5. Metal pipeline state creation — fast, may skip progress
- `SimulationWorker.start()` should accept an optional progress callback or publish to a `PassthroughSubject` that `GameModel` bridges to `@Published var loadingProgress: LoadingProgress?`

**Integration points**:
- `GameModel.init()`: show loading screen immediately
- `SimulationWorker` / `CaveRun`: emit progress during `init` or first tick before publishing first snapshot
- `HostView`: conditionally render `LoadingView` while `model.loadingProgress != nil && model.currentBundle == nil`
- Dismiss when first frame arrives (existing `renderGeneration` or `snapshot` publisher)

**Release build constraint**: The loading screen must work in Release (no Debug-only code paths). Metal shader compilation errors must not block the loading screen from appearing.

## Acceptance

- [ ] App launch → loading screen appears instantly (<100 ms)
- [ ] Status text updates through: world gen → creatures → audio → shaders
- [ ] At least one stage shows numeric progress `Current / Total (X%)`
- [ ] Loading screen dismisses smoothly when world renders (first frame)
- [ ] No loading screen shown on `R` (restart same seed) or `N` (new run) — those reuse worker, only brief "Restarting…" toast if needed
- [ ] Works in both Debug and Release configurations
- [ ] All existing tests pass
- [ ] `scripts/checks.sh --full` passes (includes Release launch check)

## Verification

```bash
# Build and launch Release
xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath DerivedData/mac-release CODE_SIGNING_ALLOWED=NO build
DerivedData/mac-release/Build/Products/Release/Noirpx.app/Contents/MacOS/Noirpx
# Observe: loading screen appears, text updates, dismisses when world visible
```

## Implementation Notes

- Keep it simple: `LoadingView` as a `SwiftUI` view, no animations beyond text changes
- Progress callback should be synchronous and lightweight (called from simulation thread; hop to main queue for UI update)
- Do not add a loading *spinner* — the spec asks for text only
- Consider reusing the loading screen for future heavy operations (save load, biome transition) but scope this goal to initial launch only
- The `blank-screen-on-launch` fix (0.106.0) ensures a run starts automatically; this goal adds visibility into that startup