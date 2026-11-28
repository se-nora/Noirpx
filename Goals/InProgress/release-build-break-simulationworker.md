---
id: release-build-break-simulationworker
title: Fix Release build break in SimulationWorker (CaveRun.setAudioPlayback missing)
status: inprogress
priority: 1
track: infra
depends: []
blocked-by: []
areas: [apple-host]
spec-version: 1
---

## Why

Release build fails with:
```
error: value of type 'CaveRun' has no member 'setAudioPlayback'
```
at `AppleHost/SimulationWorker.swift:203`.

The `setAudioPlayback` method exists on `CaveRun` in Debug but was removed or renamed in a recent change. The worker tries to inject `AudioPlayback` into each new `CaveRun` during `applyRunControl` / `applyNewRun`.

## Acceptance

- [ ] `swift build -c release` (or `xcodebuild -configuration Release`) succeeds
- [ ] Debug build still works
- [ ] Audio playback still injected into new runs
- [ ] All tests pass: `swift test --parallel -c release`

## Implementation Notes

Root cause identified: `AppleHost/SimulationWorker.swift:203` calls `newRun.setAudioPlayback(audioPlayback)` but `CaveRun` (struct in `Sources/SimulationCore/Session/CaveRun.swift`) has no such method. Audio playback lives on the inner `Simulation` struct (`Sources/SimulationCore/Session/Simulation.swift:85` — `var audioPlayback: AudioPlayback?`).

Likely fix: replace `newRun.setAudioPlayback(audioPlayback)` with `newRun.simulation.audioPlayback = audioPlayback` (Simulation is `public private(set) var` on CaveRun, so setter must be added to CaveRun or audio set via Simulation init/method). Verify the fix compiles in both Debug and Release.

## Files to Check

- `AppleHost/SimulationWorker.swift` (line 203, 229)
- `Sources/SimulationCore/Session/CaveRun.swift` or wherever `CaveRun` is defined