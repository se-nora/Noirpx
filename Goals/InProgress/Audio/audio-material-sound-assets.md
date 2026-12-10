---
id: audio-material-sound-assets
title: Distinct sounds for acid dissolving and lava meeting water
status: inprogress
priority: 1
complexity: 2
track: noita
depends: [sfx-integrate, audio-material-contact, audio-material-contact-host]
blocked-by: []
areas: [audio, assets]
group: audio
runner: claude
---

## Why

PLAN.md pillar 6 (presentation and feel): with the contact-sound goals landed,
acid eating rock or sand plays the generic `material-contact`, and lava meeting
water plays the water splash. After this goal the player hears acid sizzle and
steam hiss, and can tell both from any other contact.

Rewritten 2026-12-09: this goal first converted two AudioGen WAVs into CAFs.
Those WAVs are non-commercial (`docs/audio-licences.md`) and are deleted by
`sfx-integrate`; the sounds now come from the Stable Audio 3 takes that
`sfx-integrate` bundles and plays with variants. No conversion is left here.

## Scope

**Before you start: Git LFS.** The `.m4a` files under `Assets/audio/sfx/` are stored
in Git LFS. Without it a checkout holds ~130-byte pointer files and nothing
decodes. Once per machine: `brew install git-lfs`, then `git lfs install`. In
this goal's worktree: `git lfs pull`. Check: every line of
`git lfs ls-files -I 'Assets/audio/sfx/**'` shows `*` (file present), not `-` (pointer
only), and `head -c 40` of any of the files does not print
`version https://git-lfs`. If the files stay pointers (no network, no LFS),
block the goal instead of working around it.

- `AppleHost/Resources/Audio/AudioManifest.json`: add the keys
  `impact-acid-rock` and `impact-acid-sand` -> sound `material/acid_sizzle`
  (4 takes), and `impact-lava-water` -> `material/steam_hiss` (4 takes), in the
  key-to-takes form `sfx-integrate` introduces. Pair entries are required: the
  resolver picks the water splash for any water pair before it looks at
  `impact-lava`. Acid dissolves only rock and sand, so the two acid keys cover
  every dissolve.
- Bundle the takes of those two sounds through `scripts/bundle-sfx-assets.sh`
  (added by `sfx-integrate`), if that goal did not bundle them already.
- This changes two expectations of `audio-material-contact-host`: lava + water
  now gives the steam hiss instead of the splash, and the manifest has more
  `impact-*` keys. Update its tests in the same change.
- Update the contact-sound mapping in `docs/interfaces/host-and-input.md`.

Non-goals: rock, sand and lava contact (`audio-mlx-sfx-existing-events`); new
triggers; simulation or resolver changes; a different sound for water quenching
fire or oil; music.

## Acceptance

- Using the bundled manifest, (acid, rock) and (acid, sand) resolve to the
  `material/acid_sizzle` takes and (lava, water) to the `material/steam_hiss`
  takes, in either order. Every other material pair resolves as before this
  goal; (fire, water) and (oil, water) stay the splash.
- Every take of both sounds loads, is played from its manifest `start_frame`,
  and plays a different take on consecutive contacts (the variant rule of
  `sfx-integrate`).
- The bundle-provenance check of `sfx-integrate` passes.
- `xcodebuild test -scheme Noirpx -destination 'platform=macOS,arch=arm64'
  -only-testing:AppleHostTests` passes for the audio test classes
  (`scripts/checks.sh` does not run them); `scripts/checks.sh <worktree> --full`
  passes; the macOS app launches.

Not provable by tests, to be listed as unverified in `## Result`: how the sounds
are perceived, their loudness against the music, and hearing them in play (pour
acid on rock, then lava onto water).

## Result
