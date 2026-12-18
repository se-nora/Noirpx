---
id: audio-occlusion-live-wiring
title: Audio occlusion — live Simulation grid wiring
status: inprogress
priority: 29
complexity: 5
track: noita
depends: [audio-occlusion-interface]
blocked-by: []
areas: [audio, host]
runner: claude
group: audio-engine
---

## Why

Connects the occlusion interface defined in `audio-occlusion-interface` to the live simulation so occlusion is audible in the real app. `AudioEngine.play()` runs on the simulation worker thread during `CaveRun.advance()`, so the worker sets `audioEngine.worldProvider = run.simulation` per tick and clears it after. `Simulation` already exposes `material(at:)`, so it conforms to `WorldProvider` via an extension — no new simulation method is needed.

## Scope

**Files to change:**

1. `Sources/AppleHost/SimulationWorker.swift` — in `advanceRun()`, set `audioEngine.worldProvider = run.simulation` before advancing and clear (`nil`) afterward with `defer`
2. `Sources/AppleHost/AudioEngine.swift` (extension) — `extension Simulation: WorldProvider {}` (conformance via existing `material(at:)`)
3. `AppleHostTests/AudioEngineOcclusionTests.swift` — integration test through `SimulationWorker` injection (world→mock solid wall → attenuated capture)

**Conformance:**
```swift
extension Simulation: WorldProvider {
    // `material(at:)` already matches `func materialAt(_ pos: CellPosition) -> Material`
}
```
`materialAt` naming differs from existing `material(at:)`, so the extension may add a `materialAt(_:)` forwarding to `material(at:)`.

**Threading boundary:** Provider is read-only and sampled on the worker thread during the tick only. Never read `GameModel.snapshot` (main-thread) from the worker.

## Acceptance

- `Simulation` conforms to `WorldProvider` (compiles)
- `SimulationWorker.advanceRun()` sets/clears `audioEngine.worldProvider` per tick without race
- Integration test: explosion behind a solid wall captured with occlusion factor; unobstructed → full spatial gain
- Existing audio tests unmodified and passing
- `swift test --parallel -c release` green

## Non-Goals

- Optimized raycast / chunk-local DDA (future `audio-occlusion-optimization`)
- Frequency-dependent or per-material attenuation

## Result
