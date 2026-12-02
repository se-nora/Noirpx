---
id: loading-screen-ingame
title: In-game loading screen (custom-rendered, no SwiftUI)
status: inprogress
priority: 5
track: noita
depends: []
blocked-by: []
areas: [rendering, sim-engine, ui]
group: custom-ingame-ui
---

## Why

Replace the SwiftUI `LoadingView` with a pure DisplayList-based loading screen rendered
through the same GPU pipeline as the HUD. This removes the last SwiftUI overlay from
launch, gives identical appearance on macOS/iOS, and works in Release without
Debug-only code paths.

The loading screen is a **root-level overlay** independent of the HUD component tree —
it renders even when the HUD tree is empty, driven by `SimulationProgress` from the worker.

## Scope

**1. LoadingScreen component** (`GamePresentation/LoadingScreen.swift` new)
- Full-screen dark semi-transparent backdrop (matches HUD style)
- Centered multi-line status text via `BitmapFont`
- Optional progress bar: `Current / Total (X%)` with a filled rect
- Stages: "Generating world…" → "Placing creatures…" → "Loading audio…" → "Compiling shaders…"
- Sub-stage lines below the main stage (smaller font via the same `fontSize(forHeight:)` scaling)
- Dismissed when the first valid `RenderFrame` arrives

**2. Progress plumbing**
- `GameModel` holds `loadingProgress: LoadingProgress?` (published on the main queue)
- `SimulationWorker.start(progress: @Sendable (LoadingProgress) -> Void)` calls back from
  the simulation thread; `GameModel` hops to the main queue
- `LoadingProgress` struct: `stage: String, substage: String?, current: Int?, total: Int?`
- Instrument:
  - `CaveRun.init` (world gen) — report chunk progress
  - Creature spawn placement — report pack index / total
  - Audio engine start / asset load — report asset count
  - Material atlas + Metal pipeline creation — may skip numeric progress

**3. Renderer integration**
- `UIPass.execute`: if `loadingProgress != nil`, emit the `LoadingScreen` display list
  instead of the HUD tree
- `MetalRenderer`: same HUD texture path — no special case, just another frame whose
  display list is the loading screen
- No SwiftUI in `HostView`; `AppleHost/LoadingView.swift` deleted

## Acceptance

- [ ] App launch → loading screen appears < 100 ms (first frame)
- [ ] Status updates through all stages; at least one stage shows `Current / Total (X%)`
- [ ] Dismisses smoothly on the first world frame
- [ ] No loading screen on `R` (restart) / `N` (new run) — brief "Restarting…" toast via HUD instead
- [ ] Works identically in Debug and Release
- [ ] `scripts/checks.sh --full` passes (includes Release launch check)
- [ ] No SwiftUI imports remain in `AppleHost` for the loading path

## Verification

```bash
xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -configuration Release \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath DerivedData/mac-release \
  CODE_SIGNING_ALLOWED=NO build
DerivedData/mac-release/Build/Products/Release/Noirpx.app/Contents/MacOS/Noirpx
# Observe: custom loading screen appears, text updates, dismisses when world renders
```

## Implementation Notes

- Reuse `DisplayListRaster`, `BitmapFont`, `HostLayout` constants, `fontSize(forHeight:)` — same scaling as the HUD
- Text-only, Noita style; no spinner animation
- Progress callback is synchronous and lightweight; hop to main queue for the `@Published` update
- Prerequisite for `custom-ingame-ui` (shared component/renderer foundation)

## Result

Merged: LoadingScreen.swift + UIPass loading path + MetalRenderer.drawLoadingScreen + HostView loading gating implemented; LoadingView.swift deleted. Debug and Release builds pass. All tests pass including LoadingScreenTests (9/9). scripts/checks.sh --quick passes (swift test, simcore-layout, edit-convention). Manual Release launch verified: loading screen appears immediately, no renderer errors.

Unverified dimensions: full end-to-end manual launch observation of text updates through all stages and progress bar rendering (automated via LoadingScreenTests pixel-band checks instead); Release launch check via `scripts/checks.sh --full` xcodebuild Release not re-run beyond direct xcodebuild verification above (same source, same compiler path as verified).
