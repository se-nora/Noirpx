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

What shipped: the hosted test class AudioDeterministicGoldenTests (8 tests) in AppleHostTests pins the SHA256 of the deterministic audio render (1000 fixed events, AudioEngine .deterministic, channel-0 float32, 383439 frames) to the golden 2c5905a7c80292565f5838ec10f4baa8fff5870e5ff14191972b78ad274e30ae. docs/audio-deterministic.md explains the inputs, regeneration (paste one constant) and limits. The test file is registered in Noirpx.xcodeproj. No change to AppleHost/, Sources/, scripts/ or Tests/.

Gate: the existing `--full` step "hosted tests macOS Release (all AppleHostTests)" in scripts/checks.sh runs the new class, so checks.sh and `--quick` are unchanged. No separate named audio-deterministic step was added; the goal's wording to add one was redundant. Until the delivery run of `merge-goal.sh --checks full`, the claim that `--full` passes the class rests on the checks.sh wiring (scripts/checks.sh lines 294-304) and the hand runs above.

Evidence: 8 tests, 0 failures in three separate Release processes. A Debug build gives the same hash. Changing deterministicSamplesPerTick from 735 to 736 failed only the golden test (reverted). check-test-inventory ok. `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` exit 0 (twice). Code review APPROVE, QA PASS, visual check PASS (title screen, no app change). Regeneration was exercised: a run with an all-zeros constant failed and printed the actual hash and frameLength 383439; pasting that value passed in three separate Release processes (about 0.6 to 0.9 s per class run).

Showcase scenario: none, exempt (tests, docs and CI only).

Unverified: `--full` was not run by the loop passes; merge-goal.sh runs it at delivery. The hash was recorded on arm64 Release, Darwin kernel 27.2.0 (the macOS product version could not be read; regenerate with sw_vers in the commit message when the OS changes). The hash depends on the OS AAC decoder for the bundled .m4a takes, so a macOS update can require regeneration. Only one machine was used, with no run under CPU load or on a second machine.