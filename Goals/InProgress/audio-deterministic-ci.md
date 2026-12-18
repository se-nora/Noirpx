---
id: audio-deterministic-ci
title: Deterministic audio CI — buffer hash regression gate
status: inprogress
priority: 25
complexity: 4
track: infra
depends: [audio-deterministic-scheduler]
blocked-by: []
areas: [audio, test, ci]
runner: claude
group: audio-engine
---

## Why

The deterministic audio scheduler (`audio-deterministic-scheduler`) produces bit-identical PCM buffers for identical event sequences. Until a CI regression gate exists, a change to the scheduler, the mixer, or an audio asset can silently break determinism. This goal adds a CI job that captures the golden buffer hash and fails on regression, ensuring audio determinism is preserved once the deterministic contract exists.

## Scope

**Depends on** `audio-deterministic-scheduler` (adds `EngineStartMode.deterministic`, `renderDeterministicBuffer()`). Until it merges, this goal sits in `waiting` state.

- **Test** (`AppleHostTests/AudioDeterministicGoldenTests.swift`):
  - Fixed seed event sequence (1000 events: explosions, spells, creatures, materials, ambients)
  - Run `AudioEngine(engineStartMode: .deterministic)` with sequence
  - Capture `renderDeterministicBuffer()` → `Data` → SHA256 hash
  - Compare against hardcoded SHA256 constant inside `AudioDeterministicGoldenTests.swift` (matches existing precedent: `CaveWorldGenTests.swift` hardcodes its digest constant)
  - Fail with a clear mismatch message if hash differs
- **Golden hash generation** (one-time, local):
  - Run the deterministic render once, compute SHA256, paste the constant into `AudioDeterministicGoldenTests.swift`
  - Commit test source change; regenerate the constant on intentional audio changes (new assets, mix changes, scheduler fixes)
- **CI integration** (`scripts/checks.sh --full`, NOT `--quick`):
  - Add `audio-deterministic` check to `--full` tier only (opt-in slow tier; a 1000-event deterministic render + SHA256 exceeds the `--quick` 3 s/test budget)
  - Runs `xcodebuild test -project Noirpx.xcodeproj -scheme Noirpx -destination 'platform=macOS,arch=arm64' -only-testing:AppleHostTests/AudioDeterministicGoldenTests -configuration Release` (AppleHostTests is an Xcode-only target; `swift test` does not run it)
  - Fails if hash mismatches
- **Documentation** (`docs/audio-deterministic.md`):
  - How to regenerate the hardcoded SHA256 constant when intentional audio changes land
  - Hash format, test command, acceptance criteria

Out of scope: Cross-platform hash stability (Apple-only), perceptual audio comparison (bit-identical only), real-time audio capture in CI (headless deterministic mode only), golden hash generation inside CI (local one-time only).

## Acceptance

- `AudioDeterministicGoldenTests` passes with current golden hash (two runs → identical SHA256)
- `scripts/checks.sh --full` includes and passes the audio deterministic check; `--quick` unchanged
- Intentional audio change (e.g., volume curve tweak) → test fails with clear hash mismatch message
- Regeneration: paste new SHA256 constant into test source; test passes after commit
- No false positives from non-deterministic sources (thread timing, RNG)

## Non-Goals

- Perceptual audio diff (bit-identical is the contract)
- Cross-architecture hash comparison (M-series only)
- Real-time audio capture in CI (headless deterministic mode only)
- Running in `--quick` tier (budget guard)

## Result