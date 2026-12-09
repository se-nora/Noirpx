---
id: audio-mlx-sfx-existing-events
title: Play the generated sound effects for explosions, spells and material contact
status: todo
priority: 61
complexity: 4
track: noita
depends: [audio-material-sound-assets, audio-sfx-pcm-encoding-fix, audio-material-contact-host]
blocked-by: []
areas: [audio, assets]
runner: claude
group: audio
---

## Why

PLAN.md pillar 6 (presentation and feel). `generate-audio-assets-mlx` committed
22 original sound effects to `Assets/audio/sfx/`, but the game only plays
`.caf` files bundled in `AppleHost/Resources/Audio/` and named in
`AudioManifest.json`. Apart from the two that `audio-material-sound-assets`
bundles, none of them reach the player. Events for explosions, spell casts and
material contact already exist, so the generated sounds for those can be
bundled without any change to the simulation. After this goal, explosions,
spell casts and contacts with rock, sand, water, fire and lava use the
generated recordings in place of the procedural tones.

## Scope

**Licence and replacement (2026-12-09).** The AudioGen WAVs this goal converts
are non-commercial (CC-BY-NC 4.0 weights, `docs/audio-licences.md`): what it
bundles from them is for development builds only and must not reach a release.
`sfx-integrate` later replaces every bundled file converted from them with the
Stable Audio 3 takes in `Assets/audio/sfx/<category>/` and deletes the WAVs.
The lasting part of this goal is its events, call sites, resolver and manifest
keys; keep the conversions simple.

- Extend the fixed table in `scripts/convert-sfx-assets.py` (added by
  `audio-material-sound-assets`) with one row per file below. Each row now
  carries its own length window and target peak. The output format stays mono,
  44.1 kHz, Float32 CAF, with the same trim, fade and normalisation steps.

  | Source in `Assets/audio/sfx/` | Bundled as | Played for | Length | Peak |
  |---|---|---|---|---|
  | `explosion_small.wav` | `explosion-low.caf` | explosion, power < 100 | 0.6-1.2 s | ~0.35 |
  | `explosion_large.wav` | `explosion-medium.caf` | explosion, power 100-299 | 1.0-1.6 s | ~0.45 |
  | `explosion_large.wav` | `explosion-high.caf` | explosion, power >= 300 | 1.6-2.5 s | ~0.55 |
  | `magic_cast.wav` | `spell.caf` | `spellCast` default | 0.3-0.8 s | ~0.3 |
  | `rock_crumble.wav` | `impact-rock.caf` | `impact-rock` | 0.3-0.8 s | ~0.25 |
  | `sand_shift.wav` | `impact-sand.caf` | `impact-sand` | 0.3-0.8 s | ~0.2 |
  | `lava_bubble.wav` | `impact-lava.caf` | `impact-lava` | 0.3-0.8 s | ~0.25 |
  | `water_splash.wav` | `water-splash.caf` | water pairs | 0.3-0.8 s | ~0.25 |
  | `fire_crackle.wav` | `fire-crackle.caf` | fire pairs | 0.3-0.8 s | ~0.2 |

  The three explosions replace the procedural files of the same name. The
  two explosion files cut from `explosion_large.wav` must differ (different
  length and fade, at the least). `spell.caf`, `water-splash.caf` and
  `fire-crackle.caf` also replace their procedural files. `spell-fireball.caf`
  stays procedural.
- `AppleHost/Resources/Audio/AudioManifest.json`: add `impact-rock`,
  `impact-sand` and `impact-lava`, each pointing to the file of the same name.
  The other keys already point to the right file names.
- `scripts/generate-audio-assets.py` no longer generates the six replaced
  files; remove them from it, and remove them from the content test
  `AppleHostTests/AudioAssetContentTests.swift` (added by
  `audio-sfx-pcm-encoding-fix`), which keeps covering the procedural files
  that remain. Add the converted files to the converter's own determinism and
  content checks instead.
- `Noirpx.xcodeproj` entries for the three new `impact-*.caf` files (the folder
  is not filesystem-synced).
- Update the asset table in `docs/interfaces/host-and-input.md`.

Use the committed WAVs as they are; do not regenerate them. If a source is
missing or silent, block the goal. Any regeneration the project owner then asks
for runs one audio generation at a time, never in parallel.

Non-goals: sounds that need a new event (`audio-mlx-sfx-new-events`);
`water_flow`, `gas_hiss`, `door_open`, `door_close` and `electric_zap`, which
nothing in the game would play; per-spell sounds other than the default;
simulation or resolver changes; music.

## Acceptance

- Using the bundled manifest, (rock, rock) resolves to `impact-rock`, (sand,
  sand) to `impact-sand` and (lava, lava) to `impact-lava`; pairs with water
  still give `water-splash`, other pairs with fire `fire-crackle`, and the
  pairs mapped by `audio-material-sound-assets` keep their files.
- Each converted file, decoded: 1 channel, 44,100 Hz; duration and peak within
  its row's window (peak within ±0.03 of the target); RMS at least 0.01; no
  sample above 0.05 in the first 1 ms or the last 5 ms. `explosion-medium` and
  `explosion-high` have different sample data.
- Running `scripts/convert-sfx-assets.py` twice yields sample data identical to
  the committed `.caf` files.
- `scripts/generate-audio-assets.py` no longer writes any of the six replaced
  files, and the content test covers exactly the procedural files still
  bundled.
- Every file named in the manifest loads through `AudioAssetLoader`, and the
  bundled-size test includes the new files and passes.
- `xcodebuild test -scheme Noirpx -destination 'platform=macOS,arch=arm64'
  -only-testing:AppleHostTests` passes for the audio test classes
  (`scripts/checks.sh` does not run them); `scripts/checks.sh <worktree> --full`
  passes; the macOS app launches.

Not provable by tests, to be listed as unverified in `## Result`: how the
sounds are perceived (a 16 kHz source has nothing above 8 kHz), their loudness
against each other and the music, and hearing them in play.
