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

Landed: a `SnapshotWorldProvider` over the last published snapshot, the
`AudioOcclusionWorldSink` seam (`AudioEngine` stores the world in `.real` and
`.skipped`, no-op in `.deterministic` and `.disabled`), and the simulation
worker installing the provider for each Cave Run pump and clearing it when the
pump ends, with `GameModel` injecting the engine as the sink. The default
`.real` engine now muffles sounds behind walls in Cave Runs. Occlusion sees the
previous tick's state, so an explosion's sound plays before its cells are
destroyed. 15 tests in `AppleHostTests/AudioOcclusionLiveWiringTests.swift`
cover the provider, the mode gate, the worker install and clear paths, an
explosion behind two wall cells attenuated by 0.5^2, the clear line equal to
the mix gain, and identical digests with and without the sink. The frozen
occlusion test files are untouched.

Deviations from the goal text: `extension Simulation: WorldProvider` is replaced
by the snapshot provider, because `Simulation` is a non-Sendable struct mutated
each tick, a per-tick copy shares the ChunkTable and phasedScratch and forces a
chunk-storage detach, its `Material` does not match `Material?`, and the core
must not depend on the host protocol. The goal's `Sources/AppleHost` paths were
wrong: the directory is `AppleHost/`. `AppleHostTests` run through xcodebuild /
`scripts/checks.sh --full`, not `swift test`.

Unverified: audible muffling needs `--sound` and ears (headless uses
`.disabled`). Streamed runs and the sandbox get no live occlusion; streamed runs
emit no audio today. The showcase scenario is exempt (audio-only change, no
visible behavior). The visual check (headless cave run and title captures,
audio engine disabled there) is recorded via goalq and proves only that the app
starts and renders.

`swift test --parallel -c release` and the full AppleHostTests suite were not
run before delivery; the SwiftPM package does not build `AppleHost/` and
`Sources/` and `Tests/` are unchanged, so the delivery gate
(`scripts/checks.sh --full`) is the first full run. Freedom from races rests on
the design (install, clear and `play()` all run on the worker thread;
`worldProvider` is lock-guarded; the provider holds an immutable snapshot); no
concurrent stress test exercises it. The occlusion walk runs per positioned
sound on the worker thread and was not timed; there is no iPhone measurement.
Follow-ups for planning: a `--sound` listening check,
`audio-occlusion-optimization` (faster DDA walk with a per-sound cost
measurement), occlusion for streamed runs once they emit audio.
