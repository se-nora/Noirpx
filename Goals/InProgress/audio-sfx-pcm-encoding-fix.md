---
id: audio-sfx-pcm-encoding-fix
title: Fix mis-encoded procedural sound effects
status: inprogress
priority: 16
complexity: 3
track: noita
depends: [audio-assets]
blocked-by: []
areas: [audio, assets]
group: audio-engine
---

## Why

PLAN.md pillar 6 (feel) needs sound that is recognisable. Every procedurally
synthesized sound effect shipped today is corrupt: `write_wav` in
`scripts/generate-audio-assets.py` packs float32 values into a `wave` file that
declares 4-byte integer PCM, so `afconvert` reads the float bit patterns as
integers. The result is a near-square-wave buzz. Measured on the bundled files,
the share of samples with 0.40 < |x| < 0.52 is 50-73% (for example
`creature-hurt.caf` 57%, `spell.caf` 73%) and peaks are about 0.72, although the
script's amplitudes are 0.08-0.55. After this goal the player hears short
decaying tones, a four-note spell arpeggio, layered tone-and-noise explosions
and quiet ambient drones.

## Scope

- `scripts/generate-audio-assets.py`:
  - Write integer PCM correctly (int16, `sampwidth` 2) before converting. Keep
    the bundled format: mono, 44.1 kHz Float32 CAF.
  - Mix layers that are meant to sound together. `+` on sample lists
    concatenates, so `explosion-low/medium/high` and `creature-death` play a
    tone and then a noise burst, and `ambient-surface` / `ambient-mine` play
    their drones one after another. `spell`, `creature-hurt` and
    `material-contact` stay sequential.
- Regenerate exactly these 12 files in `AppleHost/Resources/Audio/`:
  `explosion-low`, `explosion-medium`, `explosion-high`, `spell`,
  `spell-fireball`, `creature-hurt`, `creature-death`, `material-contact`,
  `water-splash`, `fire-crackle`, `ambient-surface`, `ambient-mine`.
- New `AppleHostTests/AudioAssetContentTests.swift` (added to
  `Noirpx.xcodeproj`) that decodes the bundled files and checks their content.

Notes for the delivery pass:
- The script also emits silent `impact-*` files that are not in the repository.
  Do not commit them (generate into a temporary directory and copy the 12).
- `scripts/checks.sh` does not run `AppleHostTests`; run them with
  `xcodebuild test`.
- The `music-*.caf` files (int16, 48 kHz stereo) were not made by this script
  and do not show the fault in the two files sampled. They are out of scope.
- `generate-audio-assets-mlx` names a script `scripts/generate_audio_assets.py`,
  which differs from this one only by underscores. Do not merge or rename them
  here.

Out of scope: new sounds, manifest changes, music, `impact-*` assets, engine
code, mlx generation.

## Acceptance

- A content test over all 12 files fails on the current assets (the delivery
  pass records that run) and passes after regeneration.
- For each file the peak is at most the sum of its layer amplitudes + 0.01 and
  at least half that sum (so silence fails). Bounds before the +0.01:
  `explosion-low` 0.50, `explosion-medium` 0.70, `explosion-high` 0.90,
  `creature-death` 0.55, `creature-hurt` 0.30, `spell` 0.20, `spell-fireball`
  0.43, `material-contact` 0.20, `water-splash` 0.25, `fire-crackle` 0.20,
  `ambient-surface` 0.11, `ambient-mine` 0.22.
- The four `spell` segments have dominant frequencies 520, 660, 880 and 1100 Hz
  (±5%); the two `creature-hurt` segments 220 and 180 Hz (±10%).
- Durations (±0.01 s): explosions 0.6 / 0.8 / 1.0, `creature-death` 0.5, each
  ambient bed 2.0.
- Running the script twice yields identical sample data.
- `git diff --name-only main...HEAD -- AppleHost/Resources` lists exactly the 12
  `.caf` files; none is added or removed.
- All files load as mono 44.1 kHz through `AudioAssetLoader`.
- `xcodebuild test -scheme Noirpx -destination 'platform=macOS,arch=arm64'
  -only-testing:AppleHostTests/AudioAssetContentTests
  -only-testing:AppleHostTests/AudioAssetLoaderTests` passes;
  `scripts/checks.sh <worktree> --full` passes; the macOS app launches.

Not provable by tests, to be listed as unverified in `## Result`: how the sounds
are perceived and their loudness against the music (the fixed effects are much
quieter than the current buzz).

## Result
