---
id: input-adapters-module
title: Create InputAdapters SwiftPM target
status: inprogress
priority: 40
complexity: 4
track: infra
depends: []
blocked-by: []
areas: [input-adapters]
runner: claude
group: input-controls-core
---

## Why

The input-controls-core slice needs a dedicated `InputAdapters` module to house the platform-agnostic `InputSnapshot` contract, `InputAdapter` protocol, and platform-specific adapters (keyboard/mouse, touch, gamepad). This module depends on `SimulationCore` (for `CellPosition`, `Material`) and `GamePresentation` (for `BrushFootprint` if needed), but **not** on `AppleHost`. The adapters live here; `AppleHost` imports `InputAdapters` and uses the factory.

## Scope

- Add `InputAdapters` target to `Package.swift` (depends on `SimulationCore`, `GamePresentation`)
- Create `Sources/InputAdapters/` directory
- Add target to Xcode project (Noirpx.xcodeproj) for macOS and iOS
- Ensure module compiles for both platforms

## Acceptance

- `swift build` succeeds with new `InputAdapters` target
- Xcode project builds `InputAdapters` for macOS and iOS
- `import InputAdapters` works from `AppleHost` targets
- No circular dependencies (InputAdapters → SimulationCore, GamePresentation only)

## Result

Added the `InputAdapters` library target (depends on `SimulationCore` only) with a
placeholder source file, and linked its product into the `Noirpx` app target for
macOS and iOS. No public types yet.

- `GamePresentation` is not a dependency yet; `input-snapshot-contract` adds it
  if its types need it.
- No showcase scenario: the change has no visible or behavioral effect.

Unverified: no source writes `import InputAdapters` yet (resolution is inferred
from the product link and both app builds); iOS was built for the generic
Simulator only, not a device; no debug-configuration `swift build`; no device
performance measurement.