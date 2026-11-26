---
id: audio-deterministic-ci
title: Deterministic audio CI — buffer hash regression gate
status: planning
priority: 18
track: infra
depends: [audio-deterministic-scheduler]
blocked-by: []
areas: [audio, test, ci]
group: audio-engine
---

## Why

The deterministic scheduler (`audio-deterministic-scheduler`) produces bit-identical buffers for identical event sequences. This goal adds a CI job that captures the golden buffer hash and fails on regression, ensuring audio determinism is preserved.

## Scope

- **Test** (`AppleHostTests/AudioDeterministicGoldenTests.swift`):
  - Fixed seed event sequence (1000 events: explosions, spells, creatures, materials, ambients)
  - Run `AudioEngine(engineStartMode: .deterministic)` with sequence
  - Capture `renderDeterministicBuffer()` → `Data` → SHA256 hash
  - Compare against stored golden hash (in test bundle: `golden-audio-buffer.sha256`)
  - Fail if hash differs
- **Golden hash generation** (one-time, local):
  - Script `scripts/generate-audio-golden-hash.sh` runs the test, writes hash to `AppleHostTests/Resources/golden-audio-buffer.sha256`
  - Commit hash file to repo
- **CI integration** (GitHub Actions / local `scripts/checks.sh`):
  - Add `audio-deterministic` check to `scripts/checks.sh --quick`
  - Runs `swift test --filter AudioDeterministicGoldenTests -c release`
  - Fails if hash mismatches
- **Documentation** (`docs/audio-deterministic.md`):
  - How to regenerate golden hash when intentional audio changes land
  - Hash format, test command, acceptance criteria

Out of scope: Cross-platform hash stability (Apple-only), perceptual audio comparison (bit-identical only), performance benchmarking.

## Acceptance

- `AudioDeterministicGoldenTests` passes with current golden hash
- `scripts/checks.sh --quick` includes and passes the audio deterministic check
- Intentional audio change (e.g., volume curve tweak) → test fails with clear hash mismatch message
- Regeneration script produces new hash; test passes after commit
- No false positives from non-deterministic sources (thread timing, RNG)

## Non-Goals

- Perceptual audio diff (bit-identical is the contract)
- Cross-architecture hash comparison (M-series only)
- Real-time audio capture in CI (headless deterministic mode only)

## Result