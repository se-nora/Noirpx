---
id: audio-assets-music-layers-engine-crossfade
title: 2 s equal-power crossfade on biome transition
status: inprogress
priority: 25
track: noita
depends: [audio-assets-music-layers-engine-dual]
blocked-by: []
areas: [audio]
group: audio-engine
---

## Why

Seamless biome transitions — the core feature that distinguishes layered music from a single ambient bed. The crossfade must be deterministic (same biome sequence → same mixed buffer).

## Scope

Changes to `Sources/AppleHost/AudioEngine.swift`:

- Add crossfade state on `audioQueue` (serial, no locks needed):
  - `currentBiome: String?` — biome currently playing at full gain
  - `targetBiome: String?` — biome being crossfaded to
  - `crossfadeRemaining: TimeInterval` — seconds remaining in crossfade (0…2.0)
  - `baseGain: Float` — current gain of base layer (0…1)
  - `layer1Gain: Float` — current gain of layer1 layer (0…1)
- On `ambientBed(biome: newBiome, ...)` event in `play(_:)`:
  - If `newBiome == currentBiome` → no-op (already playing)
  - Else if `crossfadeRemaining > 0` → interrupt current crossfade, start new one from current gains
  - Else: `targetBiome = newBiome`, `crossfadeRemaining = 2.0`, `currentBiome` stays until crossfade completes
- In `drainPending()` (called on `audioQueue` for each batch):
  - If `crossfadeRemaining > 0`:
    - `dt = timeSinceLastDrain` (or fixed tick delta from simulation tick rate)
    - `crossfadeRemaining = max(0, crossfadeRemaining - dt)`
    - `progress = 1 - crossfadeRemaining / 2.0`
    - Equal-power curve: `baseGain = cos(progress * π/2)`, `layer1Gain = sin(progress * π/2)`
    - Update **both** player nodes' `volume = effectiveMusicVolume * layerGain`
    - When `crossfadeRemaining ≤ 0`:
      - Stop old `currentBiome` players (if any)
      - `currentBiome = targetBiome`
      - `targetBiome = nil`
      - `baseGain = 1.0`, `layer1Gain = 0.0` (ready for next transition)
- Deterministic: gain calculation uses pure math (`cos/sin`), no RNG. Same biome sequence → identical gain curve.

## Acceptance

- Biome A → Biome B triggers 2 s crossfade; gain sum of squares ≈ 1.0 throughout (equal-power)
- Base gain goes 1→0, layer1 gain goes 0→1 smoothly
- Rapid transitions (A→B→C within 1 s) handle correctly (crossfade to C starts from current gains)
- Deterministic mode: identical biome sequence → identical mixed buffer (verified in tests sub-goal)
- No audio clicks or glitches during crossfade

## Non-Goals

- Adaptive horizontal re-sequencing
- Per-layer ducking (ducking applies to `musicMixer` globally)

## Result