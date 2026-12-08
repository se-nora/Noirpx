---
id: audio-occlusion-interface
title: Audio occlusion — protocol, DDA math, and play() multiply
status: planning
priority: 28
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [audio, host]
runner: claude
group: audio-engine
---

## Why

Defines the read-only material query protocol, the pure DDA raycast math, and wires `occlusionGain` into `AudioEngine.play()`. The provider is injected for tests; `worldProvider == nil` returns 1.0 so the running app is unchanged. This is the first of two slices; the live grid wiring is `audio-occlusion-live-wiring`.

## Scope

**Files to change:**

1. `Sources/AppleHost/SpatialAudio.swift` — add pure function `occludesAudio(_: Material) -> Bool`
2. `Sources/AppleHost/AudioEngine.swift` — add `WorldProvider` protocol, `weak var worldProvider`, `occlusionGain(eventPos:listenerPos:) -> Float`, multiply into `gain` in `play()`
3. `AppleHostTests/AudioEngineOcclusionTests.swift` — new test file

**Protocol (in `AudioEngine.swift`):**
```swift
protocol WorldProvider: Sendable {
    func materialAt(_ pos: CellPosition) -> Material
}
```
`Simulation` conforms implicitly via `material(at:)`. Tests implement a mock.

**Occlusion materials (`occludesAudio` in `SpatialAudio.swift`):**
Only dense, sound-blocking solids:
```swift
func occludesAudio(_ material: Material) -> Bool {
    switch material {
    case .solid, .sanctuaryWall, .crystal, .gold: return true
    default: return false
    }
}
```
`.sand`, `.pitch`, `.ice`, `.gunpowder` do **not** occlude (granular/friable). This is distinct from `blocksCharacter`.

**DDA raycast `occlusionGain(eventPos:listenerPos:)`:**
- If `worldProvider == nil` → return `1.0`
- Ray from `eventPos` to `listenerPos` (exclusive of both endpoints; same-cell → 1.0)
- Standard 2D DDA on integer grid (`CellPosition.x/y` are `Int`)
- For each cell on the ray: if `occludesAudio(provider.materialAt(cell))` → `gain *= 0.5`
- Clamp to `[0.0, 1.0]`; early-out when gain reaches `0.0`
- Deterministic: pure function of positions + provider; no RNG
- Negative coordinates handled correctly (DDA uses integer arithmetic)

**`AudioEngine.play()` integration:**
```swift
// After SpatialAudio.mix(...)
let spatialGain = mix.gain
let finalGain = spatialGain > 0 ? spatialGain * occlusionGain(eventPos: eventPos, listenerPos: listenerPos) : 0
// Use finalGain in PendingItem
```
Only compute occlusion when spatial gain > 0 (bounds ray length to `maxDistance = 60` cells).

**Tests (`AudioEngineOcclusionTests.swift`):**
- Stub test: `worldProvider = nil` → `occlusionGain == 1.0`
- Mock provider: horizontal/vertical/diagonal ray through 0/1/2/3 occluding cells → gain `1.0 / 0.5 / 0.25 / 0.125` ± 0.001
- Same-cell event/listener → `1.0`
- Negative coordinates → correct DDA steps
- Early-out: 10 occluders → gain `0.0`
- Integration: inject mock provider into `AudioEngine`; `play(.explosion(...))` captures `pendingItems` gain = `spatialGain * occlusionGain`
- Determinism: 1000 identical inputs → identical outputs
- Performance: 1000 raycasts of length ≤ 60 < 1 ms on M3 (Release)

**Cross-ref note for `audio-spatial-3d-doppler`:** When `mix3D` lands, its `play()` rewrite must retain the `gain * occlusionGain(...)` multiplication. Both goals share `areas: [audio, host]` so they serialize safely.

## Acceptance

- `AudioEngine.occlusionGain` compiles and returns `1.0` when `worldProvider == nil`
- Mock provider tests: single occluder → `0.5 ± 0.001`; two → `0.25 ± 0.001`; diagonal DDA steps correct
- Integration test: injected provider → captured gain includes occlusion factor
- Same-cell / negative coords / early-out pass
- Performance test: 1000 raycasts < 1 ms (Release)
- All existing `AudioEngineTests` + `SpatialAudioEngineTests` pass unmodified
- `swift test --parallel -c release` green

## Non-Goals

- Live `Simulation` grid wiring (separate goal `audio-occlusion-live-wiring`)
- Doppler / `mix3D` (handled by `audio-spatial-3d-doppler`)
- Frequency-dependent attenuation
- Per-material tunable attenuation (fixed 0.5 constant)
- Chunk-local DDA optimization (future `audio-occlusion-optimization`)

## Rewrite before dispatch
It asks for a `weak var` of a provider that `Simulation` conforms to, but `Simulation` is a struct.
Fix this, then remove this section, before moving the goal to Todo.

## Result
