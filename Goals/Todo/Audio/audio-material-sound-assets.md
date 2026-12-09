---
id: audio-material-sound-assets
title: Distinct sounds for acid dissolving and lava meeting water
status: todo
priority: 60
complexity: 3
track: noita
depends: [audio-material-contact-host, audio-sfx-pcm-encoding-fix, audio-material-contact, generate-audio-assets-mlx]
blocked-by: []
areas: [audio, assets]
group: audio
---

## Why

PLAN.md pillar 6 (presentation and feel): with the contact-sound goals landed,
acid eating rock or sand plays the generic `material-contact`, and lava meeting
water plays `water-splash`. After this goal the player hears acid sizzle and
lava hiss, and can tell both from any other contact.

## Scope

**Licence and replacement (2026-12-09).** The AudioGen WAVs this goal converts
are non-commercial (CC-BY-NC 4.0 weights, `docs/audio-licences.md`): what it
bundles from them is for development builds only and must not reach a release.
`sfx-integrate` later replaces every bundled file converted from them with the
Stable Audio 3 takes in `Assets/audio/sfx/<category>/` and deletes the WAVs.
The lasting part of this goal is its events, call sites, resolver and manifest
keys; keep the conversions simple.

- Convert two of the committed `generate-audio-assets-mlx` effects and bundle
  them:

  | Source in `Assets/audio/sfx/` | Bundled in `AppleHost/Resources/Audio/` |
  |---|---|
  | `acid_sizzle.wav` | `acid-sizzle.caf` |
  | `steam_hiss.wav` | `steam-hiss.caf` |

- New `scripts/convert-sfx-assets.py` with a fixed table of source, output name,
  length and peak:
  - Output is mono, 44.1 kHz, Float32 CAF, the format of the existing effects.
    The SFX voices are connected at that format, so a 16 kHz source must be
    resampled, not only rewrapped.
  - `afconvert` decodes and resamples; a standard-library step trims leading
    silence, cuts to 0.3-0.8 s, fades in (at most 5 ms) and out (about 40 ms)
    and normalizes the peak to about 0.25. Write integer PCM correctly in the
    intermediate file.
  - No new dependency. Document the command in the script or README.
- `AppleHost/Resources/Audio/AudioManifest.json`: add
  `"impact-acid-rock": "acid-sizzle"`, `"impact-acid-sand": "acid-sizzle"` and
  `"impact-lava-water": "steam-hiss"`. Pair entries are required: the resolver
  picks `water-splash` for any water pair before it looks at `impact-lava`.
  Acid dissolves only rock and sand, so the two acid keys cover every dissolve.
- `Noirpx.xcodeproj` entries for the two files (the folder is not
  filesystem-synced).
- This changes two expectations of `audio-material-contact-host`: lava + water
  now gives `steam-hiss` instead of `water-splash`, and the manifest has five
  `impact-*` keys instead of two. Update its tests in the same change.
- Update the contact-sound mapping in `docs/interfaces/host-and-input.md`.

Use the committed WAVs as they are; do not regenerate them. If a source is
missing or silent, block the goal. Any regeneration the project owner then asks
for runs one audio generation at a time, never in parallel.

Non-goals: `rock_crumble`, `sand_shift`, `lava_bubble` and `gas_hiss` (no
planned trigger would play them); new triggers; simulation or resolver changes;
a different sound for water quenching fire or oil; music.

## Acceptance

- Using the bundled manifest, (acid, rock) and (acid, sand) resolve to
  `acid-sizzle` and (lava, water) to `steam-hiss`, in either order. Every other
  material pair resolves as before this goal; (fire, water) and (oil, water)
  stay `water-splash`.
- Both files load through `AudioAssetLoader`; every non-music asset named in the
  manifest is 1 channel at 44,100 Hz.
- Each new file, decoded: duration 0.3-0.8 s; peak 0.20-0.26; RMS at least 0.01;
  a sample above 0.01 within the first 30 ms; no sample above 0.05 in the first
  1 ms or the last 5 ms. Its samples differ from every other bundled non-music
  effect.
- Running `scripts/convert-sfx-assets.py` twice yields sample data identical to
  the committed `.caf` files.
- `grep -c '"impact-' AppleHost/Resources/Audio/AudioManifest.json` prints 5.
- `git diff --name-only main...HEAD -- AppleHost/Resources` lists exactly the two
  `.caf` files and `AudioManifest.json`.
- The bundled-size test includes the new files and passes.
- `xcodebuild test -scheme Noirpx -destination 'platform=macOS,arch=arm64'
  -only-testing:AppleHostTests` passes for the audio test classes
  (`scripts/checks.sh` does not run them); `scripts/checks.sh <worktree> --full`
  passes; the macOS app launches.

Not provable by tests, to be listed as unverified in `## Result`: how the sounds
are perceived (a 16 kHz source has nothing above 8 kHz), their loudness against
the music, and hearing them in play (pour acid on rock, then lava onto water).

## Result
