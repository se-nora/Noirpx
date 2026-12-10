---
id: audio-mlx-sfx-existing-events
title: Contact sounds for rock, sand, lava and the reactive pairs
status: inprogress
priority: 1
complexity: 3
track: noita
depends: [audio-material-sound-assets]
blocked-by: []
areas: [audio, assets]
runner: claude
group: audio
---

## Why

PLAN.md pillar 6 (presentation and feel). Material contact only distinguishes
water, fire and the acid / lava-water pairs; rock falling on rock, sand pouring
and lava splashing all play the generic `material-contact` tone. After this
goal those contacts and the reactive pairs (electricity, gas or gunpowder
catching fire) play their own generated sounds.

Rewritten 2026-12-09: this goal first converted AudioGen WAVs (explosions,
spell cast, rock, sand, lava, water, fire) into single CAFs. Those WAVs are
non-commercial (`docs/audio-licences.md`) and are deleted by `sfx-integrate`,
which also wires explosions, spell casts, water and fire to the Stable Audio 3
takes. What is left here are the contact keys no other goal adds. The id keeps
its old name.

## Scope

**Before you start: Git LFS.** The `.m4a` files under `Assets/audio/sfx/` are stored
in Git LFS. Without it a checkout holds ~130-byte pointer files and nothing
decodes. Once per machine: `brew install git-lfs`, then `git lfs install`. In
this goal's worktree: `git lfs pull`. Check: every line of
`git lfs ls-files -I 'Assets/audio/sfx/**'` shows `*` (file present), not `-` (pointer
only), and `head -c 40` of any of the files does not print
`version https://git-lfs`. If the files stay pointers (no network, no LFS),
block the goal instead of working around it.

- `AppleHost/Resources/Audio/AudioManifest.json`, in the key-to-takes form
  `sfx-integrate` introduces:

  | Key | Sound (takes) |
  |---|---|
  | `impact-rock` | `material/rock_crumble` (5) |
  | `impact-sand` | `material/sand_pour` (4) |
  | `impact-lava` | `material/lava_bubble` (4) |

- The reactive pairs, for each pair the contact resolver can already tell
  apart (check `resolveMaterialContactAsset`; adding a pair to the resolver is
  in scope only if it is a table entry, not new simulation output):

  | Pair | Sound (takes) |
  |---|---|
  | electricity with any material | `material/electric_zap` (5) |
  | gas + fire | `material/gas_whoosh` (3) |
  | gunpowder + fire | `material/gunpowder_fizz` (3) |

  A pair the resolver cannot see (because the simulation emits no contact
  for it) moves to the "needs a hook" list in `docs/sfx-plan.md` with a note,
  instead of a resolver or simulation change.
- Bundle the takes of these sounds through `scripts/bundle-sfx-assets.sh` if
  `sfx-integrate` did not bundle them already.
- Update the contact mapping in `docs/interfaces/host-and-input.md`.

Non-goals: sounds that need a new event (`audio-mlx-sfx-new-events`); the
continuous loops `material/fire`, `water_flow` and `gas_hiss` (they need a
continuous emitter, a later goal named in `sfx-integrate`); doors; simulation
changes; music.

## Acceptance

- Using the bundled manifest, (rock, rock) resolves to the `rock_crumble`
  takes, (sand, sand) to `sand_pour` and (lava, lava) to `lava_bubble`; pairs
  with water still give the splash, other pairs with fire the ignite sound, and
  the pairs mapped by `audio-material-sound-assets` keep their sounds. Each
  reactive pair in the table resolves to its sound, or is listed in
  `docs/sfx-plan.md` as needing a hook.
- Every take of every key loads, is played from its manifest `start_frame`,
  and consecutive contacts on one key play different takes.
- The bundle-provenance check of `sfx-integrate` passes.
- `xcodebuild test -scheme Noirpx -destination 'platform=macOS,arch=arm64'
  -only-testing:AppleHostTests` passes for the audio test classes
  (`scripts/checks.sh` does not run them); `scripts/checks.sh <worktree> --full`
  passes; the macOS app launches.

Not provable by tests, to be listed as unverified in `## Result`: how the
sounds are perceived, their loudness against each other and the music, and
hearing them in play.

## Result

**Nothing audible changes in play.** None of the six sounds this goal names can
be heard yet, because the simulation emits no contact that would play them.

- Wired but never emitted: `impact-rock` (`material/rock_crumble`, 5 takes),
  `impact-sand` (`material/sand_pour`, 4) and `impact-lava`
  (`material/lava_bubble`, 4), retrigger 45 ticks. No contact has rock or sand
  as its first material, and lava emits only lava + water.
- Not wired, listed as "needs a hook" in `docs/sfx-plan.md`: `electric_zap` (no
  electricity), `gas_whoosh` (no flammable gas), `gunpowder_fizz` (gunpowder is
  no contact actor).
- Follow-up that adds the emitters: `Goals/Planning/audio-contact-emitters.md`.
- Also corrected older rows in `docs/sfx-plan.md` and `generate-sfx.ps1` that
  claimed contacts the game never emits (`fire`, `water_flow`, `steam_hiss`,
  `ignite`).

Gain = 0.07580 (level of `material-contact.caf`) / mean level of the takes,
measured with an AVFoundation script (`afconvert` was not permitted); the same
method reproduces the existing acid gain 0.86. Level / peak per take:

| Take | `rock_crumble` (gain 0.81) | `sand_pour` (0.84) | `lava_bubble` (0.85) |
|---|---|---|---|
| 1 | 0.09979 / 0.862 | 0.09697 / 0.878 | 0.09960 / 0.689 |
| 2 | 0.09958 / 0.889 | 0.08777 / 0.885 | 0.09967 / 0.629 |
| 3 | 0.07637 / 0.885 | 0.09878 / 0.812 | 0.07704 / 0.893 |
| 4 | 0.09357 / 0.897 | 0.07898 / 0.900 | 0.07961 / 0.861 |
| 5 | 0.09970 / 0.672 | | |

Decoded sound effects: 31,887,588 bytes before, 35,386,212 after (budget 48 MiB).

No showcase scenario: the change is audio only, the videos carry no sound, and
no scenario can trigger these keys.

Unverified: how the takes sound; their loudness against each other and the
music; hearing them in play; the audio preload log of the launched app (reading
the system log was not permitted, so the visual check is `UNVERIFIED`; hosted
tests load all takes); iPhone.
