---
id: audio-sfx-loudness-balance
title: Even out sound-effect loudness across keys
status: inprogress
priority: 40
complexity: 3
track: noita
depends: []
blocked-by: []
areas: [audio, assets]
group: audio
runner: claude
---

## Why

PLAN.md pillar 6 (presentation and feel). Every take is levelled to -20 dBFS RMS
(`docs/sfx-plan.md`, "Level"), and each key's gain in the table of
`scripts/bundle-sfx-assets.sh` (rows `key|source|gain[|retrigger]`, written to
`AppleHost/Resources/Audio/AudioManifest.json`) sets its played level. Gains
were chosen per key ("restores the level of the sound the key replaced, limited
so that no take clips", from 0.39 to 2.16), so related sounds drift apart: the
idea that opened this goal recorded `spellHit` (`wand/spell_hit`, gain 1.10)
about 3.7 dB under the cast it follows, a figure the pass re-measures in step 1.

## Scope

Files: `scripts/bundle-sfx-assets.sh` (gain column), the regenerated
`AppleHost/Resources/Audio/AudioManifest.json`, `scripts/test-bundle-sfx-assets.sh`
if a rule is added, and a before/after table in the goal Result.

1. Measure each one-shot key's played level offline: take RMS over the louder
   half (as `scripts/audio-gen/sfx_qa.py` does) times gain, and take peak times
   gain, for every take of the key.
2. Define peer groups (player casts, creature hurt, creature death, hits, pickups,
   material contacts, UI) and list each group's spread.
3. Change gains so that within a group the played RMS spread is at most 2 dB and
   cross-group offsets that are deliberate (loud explosions, quiet footsteps)
   keep their order.
4. No key's gain times take peak exceeds 0.99.

Non-goals: new takes or events, music mix, bus or ducking levels, the retrigger
column.

## Acceptance

- The Result holds a before and after table of played RMS and peak per key and
  per peer group, produced by a script run in the pass, so the numbers are
  reproducible whatever the measured levels turn out to be.
- Every peer group's after-spread is at most 2 dB, or the group's exception is
  listed with its reason; no after-peak exceeds 0.99.
- `scripts/bundle-sfx-assets.sh` run twice changes nothing the second time and
  `scripts/test-bundle-sfx-assets.sh` passes; the audio test classes in
  `AppleHostTests` pass.
- Final judgement by ear is Nora's and is not claimed.

## Result

Every peer group now plays within 2 dB, comparing each key's level averaged
over its takes, except two creature-hurt keys that cannot reach their group
without clipping. 61 of the 90 one-shot gains changed
in `scripts/bundle-sfx-assets.sh`; no take, event, bus, ducking or retrigger
value changed. Loudness by ear is not verified and is Nora's to judge.

Tables come from the script added in this goal (level: take RMS over the louder
half times gain, averaged over a key's takes):

- before: `git show main:AppleHost/Resources/Audio/AudioManifest.json >
  .goal/before-manifest.json`, then `python3 scripts/measure-sfx-levels.py
  --manifest .goal/before-manifest.json`
- gains: `python3 scripts/measure-sfx-levels.py --propose --before
  .goal/before-manifest.json`
- after: `python3 scripts/measure-sfx-levels.py --before
  .goal/before-manifest.json` (all lines PASS)

Highest gain x peak after: 0.9889 (limit 0.99).

Exceptions, played at their peak ceiling (neither is a player cast or
`impact-fire`):

| key | limiting take | gain x peak | level |
|---|---|---|---|
| creatureHurt-crystalstalker | `sfx/creature/crystalstalker_hurt_3.m4a` | 0.9883 | -22.67 dB |
| creatureHurt-smallworm | `sfx/creature/smallworm_hurt_2.m4a` | 0.9876 | -21.78 dB |

- The wand median moves by -2.30 dB, inside the 3 dB limit; the wand exemption
  did not apply. No group median moves by more than 3 dB.
- The before table shows explosions ordered low < medium < high, and
  `SoundCatalogTests` asserts that order. Their gains are unchanged.
- There are no footstep or UI keys.
- `impact-fire` needs a specific listen: it is the onset of the fire loop only,
  and it rises by about 5.6 dB (gain 0.39 to 0.74). 0.39 matched the level of
  the sound this key replaced (`fire-crackle`): the script's gain rule, in
  force when the row was added (21ddfb721). No history gives another reason.
- The `spellHit` complaint is only partly fixed: it is now about 1.8 dB under
  the average cast (was about 4 dB), because casts were lowered and `spellHit`
  is at its peak ceiling; its quietest take still plays about 5 dB under a
  cast. Follow-up: `audio-sfx-take-level-spread`.
- The wand group is now only about 0.8 dB above pickup and material (was about
  3 dB); group order holds.
- Some single keys change a lot, `creatureDeath-splitling` by about -5.5 dB.
- `wand-part-pickup-sound` must add `itemPickup` to the pickup group, in the
  script and in the test.
- No showcase: `CaptureComparison` has no audio, so scenario MP4s are silent.
- Takes of one key still differ by more than 3 dB for `spellHit`, the two
  smallworm keys, `impact-water` and the `impact-acid-*` keys; filed as
  `audio-sfx-take-level-spread`.

Golden audio hash (arm64, Release, Darwin kernel 27.3.0): old
`2c5905a7c80292565f5838ec10f4baa8fff5870e5ff14191972b78ad274e30ae`, new
`410215fda2c9d90e1d61e7fb3546505cdd9f0e8b980dceb0464dae0d84827c04`.

Checks:

- The new balance test failed on the old gains for wand, creature hurt,
  creature death and material, and passes now.
- `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` passed: 5259
  tests passed, 61 skipped, warning gate passed.
- 430 audio, sound and music tests from `AppleHostTests` passed in Release,
  built after the last source edit. A run of the whole `AppleHostTests` target
  (1152 tests, 0 failures) predates the last `SoundCatalogTests.swift` edit.
- Running `scripts/bundle-sfx-assets.sh` a second time changes nothing and
  `scripts/test-bundle-sfx-assets.sh` passes.
- A clean macOS Release build succeeded and its bundled `AudioManifest.json`
  has the same shasum as the repository's. The headless title screen renders
  (`build/launch/sfx-balance-title/title.png`). The visual check is recorded as
  UNVERIFIED.

Not verified:

- Loudness by ear (Nora's to judge), `impact-fire` first.
- Balance of the new effect levels against music and ambience, which did not
  change.
- A windowed `--muted` launch of the built app: the permission system denied
  the command, so the live app's catalog load log was not read. The hosted
  tests load the manifest from the app bundle.
- iPhone speaker, iOS device and Intel.

Peer groups (dB; spread is loudest minus quietest key level; peak is the
highest take gain x peak):

| group | sets | median before -> after | spread before -> after | after, exceptions left out | peak before -> after |
|---|---|---|---|---|---|
| wand | 13 | -19.41 -> -21.72 | 4.19 -> 1.90 | 1.90 | 0.9837 -> 0.9837 |
| creature-hurt | 22 | -16.35 -> -17.74 | 9.58 -> 4.95 | 1.89 | 0.9696 -> 0.9883 |
| creature-death | 22 | -16.34 -> -18.79 | 7.55 -> 1.90 | 1.90 | 0.9699 -> 0.9889 |
| player | 2 | -19.48 -> -19.48 | 0.64 -> 0.64 | 0.64 | 0.9838 -> 0.9838 |
| pickup | 4 | -22.56 -> -22.56 | 0.23 -> 0.23 | 0.23 | 0.7405 -> 0.7405 |
| material | 8 | -22.52 -> -22.52 | 5.78 -> 0.46 | 0.46 | 0.9475 -> 0.9475 |
| explosion-low | 1 | -19.66 -> -19.66 | 0.00 -> 0.00 | 0.00 | 0.9637 -> 0.9637 |
| explosion-medium | 1 | -15.56 -> -15.56 | 0.00 -> 0.00 | 0.00 | 0.6641 -> 0.6641 |
| explosion-high | 1 | -13.86 -> -13.86 | 0.00 -> 0.00 | 0.00 | 0.8136 -> 0.8136 |

One-shot keys (level in dB; peak is the highest take gain x peak; rows with identical figures share a line):

| group | keys | gain | level | peak |
|---|---|---|---|---|
| wand | spellCast, spellCast-magic_missile | 1.06 -> 0.82 | -19.49 -> -21.72 | 0.3494 -> 0.2703 |
| wand | spellCast-firebolt | 1.08 -> 0.82 | -19.33 -> -21.72 | 0.4150 -> 0.3151 |
| wand | spellCast-acid_spray | 1.08 -> 0.83 | -19.33 -> -21.62 | 0.4309 -> 0.3312 |
| wand | spellCast-blood_boil | 1.06 -> 0.82 | -19.49 -> -21.72 | 0.3861 -> 0.2987 |
| wand | spellCast-bomb | 1.07 -> 0.82 | -19.41 -> -21.72 | 0.4462 -> 0.3419 |
| wand | spellCast-dig_bolt | 1.06 -> 0.82 | -19.42 -> -21.65 | 0.4027 -> 0.3116 |
| wand | spellCast-golden_touch | 1.06 -> 0.83 | -19.50 -> -21.63 | 0.5138 -> 0.4023 |
| wand | spellCast-gunpowder_blast | 1.06 -> 0.82 | -19.42 -> -21.65 | 0.4141 -> 0.3203 |
| wand | spellCast-ice_shard | 1.08 -> 0.82 | -19.33 -> -21.72 | 0.4638 -> 0.3521 |
| wand | spellCast-lava_lob | 1.08 -> 0.83 | -19.34 -> -21.63 | 0.6151 -> 0.4727 |
| wand | spellCast-steam_cloud | 1.08 -> 0.82 | -19.33 -> -21.72 | 0.3718 -> 0.2823 |
| wand | spellCast-waterjet | 1.07 -> 0.83 | -19.41 -> -21.62 | 0.4453 -> 0.3454 |
| wand | spellHit | 1.10 -> 1.10 | -23.52 -> -23.52 | 0.9837 -> 0.9837 |
| creature-hurt | creatureHurt-crawler | 1.24 -> 1.24 | -18.18 -> -18.18 | 0.8691 -> 0.8691 |
| creature-hurt | creatureHurt-basher | 1.84 -> 1.30 | -14.72 -> -17.74 | 0.9681 -> 0.6840 |
| creature-hurt | creatureHurt-scuttler | 1.08 -> 1.10 | -19.77 -> -19.61 | 0.9655 -> 0.9834 |
| creature-hurt | creatureHurt-bounder | 1.22 -> 1.25 | -18.28 -> -18.07 | 0.9638 -> 0.9875 |
| creature-hurt | creatureHurt-skitter | 1.71 -> 1.30 | -15.36 -> -17.74 | 0.9446 -> 0.7181 |
| creature-hurt | creatureHurt-emberwing | 1.58 -> 1.31 | -16.09 -> -17.72 | 0.8222 -> 0.6817 |
| creature-hurt | creatureHurt-slimeskimmer | 1.91 -> 1.30 | -14.40 -> -17.74 | 0.8770 -> 0.5969 |
| creature-hurt | creatureHurt-crystalstalker | 1.08 -> 1.11 | -22.90 -> -22.67 | 0.9616 -> 0.9883 |
| creature-hurt | creatureHurt-spitling | 1.15 -> 1.17 | -18.81 -> -18.66 | 0.9649 -> 0.9817 |
| creature-hurt | creatureHurt-chargeshade | 1.47 -> 1.30 | -16.67 -> -17.74 | 0.9678 -> 0.8559 |
| creature-hurt | creatureHurt-burstback | 1.15 -> 1.18 | -18.80 -> -18.58 | 0.9620 -> 0.9871 |
| creature-hurt | creatureHurt-turretmoth | 1.80 -> 1.30 | -14.89 -> -17.72 | 0.9686 -> 0.6995 |
| creature-hurt | creatureHurt-healmender | 1.92 -> 1.30 | -14.34 -> -17.72 | 0.9461 -> 0.6406 |
| creature-hurt | creatureHurt-cowardmite | 2.15 -> 1.34 | -13.67 -> -17.77 | 0.8692 -> 0.5418 |
| creature-hurt | creatureHurt-suicidegrub | 1.47 -> 1.29 | -16.60 -> -17.74 | 0.8424 -> 0.7392 |
| creature-hurt | creatureHurt-smallworm | 1.08 -> 1.10 | -21.94 -> -21.78 | 0.9696 -> 0.9876 |
| creature-hurt | creatureHurt-largeworm | 1.98 -> 1.29 | -14.01 -> -17.73 | 0.8469 -> 0.5518 |
| creature-hurt | creatureHurt-broodmaw | 1.69 -> 1.30 | -15.45 -> -17.72 | 0.9188 -> 0.7068 |
| creature-hurt | creatureHurt-broodmite | 1.18 -> 1.20 | -18.58 -> -18.43 | 0.9680 -> 0.9844 |
| creature-hurt | creatureHurt-splitwing | 1.79 -> 1.30 | -14.96 -> -17.73 | 0.9690 -> 0.7038 |
| creature-hurt | creatureHurt-splitling | 2.16 -> 1.30 | -13.32 -> -17.73 | 0.9685 -> 0.5829 |
| creature-hurt | creatureHurt-hexmage, creatureHurt-summoner, creatureHurt-minion, creatureHurt | 0.99 -> 1.30 | -20.10 -> -17.73 | 0.3377 -> 0.4434 |
| creature-death | creatureDeath-crawler | 1.24 -> 1.16 | -18.16 -> -18.74 | 0.9626 -> 0.9005 |
| creature-death | creatureDeath-basher | 1.84 -> 1.16 | -14.73 -> -18.74 | 0.9531 -> 0.6009 |
| creature-death | creatureDeath-scuttler | 1.08 -> 1.16 | -19.37 -> -18.75 | 0.8057 -> 0.8654 |
| creature-death | creatureDeath-bounder | 1.22 -> 1.16 | -18.32 -> -18.76 | 0.6205 -> 0.5900 |
| creature-death | creatureDeath-skitter | 1.71 -> 1.15 | -15.34 -> -18.78 | 0.9674 -> 0.6506 |
| creature-death | creatureDeath-emberwing | 1.58 -> 1.17 | -16.15 -> -18.76 | 0.9699 -> 0.7182 |
| creature-death | creatureDeath-slimeskimmer | 1.91 -> 1.15 | -14.38 -> -18.79 | 0.9489 -> 0.5714 |
| creature-death | creatureDeath-crystalstalker | 1.08 -> 1.12 | -19.87 -> -19.56 | 0.9535 -> 0.9889 |
| creature-death | creatureDeath-spitling | 1.15 -> 1.15 | -18.83 -> -18.83 | 0.7333 -> 0.7333 |
| creature-death | creatureDeath-chargeshade | 1.47 -> 1.15 | -16.66 -> -18.79 | 0.5686 -> 0.4449 |
| creature-death | creatureDeath-burstback | 1.15 -> 1.15 | -18.78 -> -18.78 | 0.4949 -> 0.4949 |
| creature-death | creatureDeath-turretmoth | 1.80 -> 1.15 | -14.90 -> -18.80 | 0.8059 -> 0.5149 |
| creature-death | creatureDeath-healmender | 1.92 -> 1.15 | -14.33 -> -18.79 | 0.9682 -> 0.5799 |
| creature-death | creatureDeath-cowardmite | 2.15 -> 1.16 | -13.37 -> -18.73 | 0.9663 -> 0.5213 |
| creature-death | creatureDeath-suicidegrub | 1.47 -> 1.14 | -16.54 -> -18.75 | 0.9650 -> 0.7484 |
| creature-death | creatureDeath-smallworm | 1.08 -> 1.11 | -20.87 -> -20.63 | 0.9587 -> 0.9853 |
| creature-death | creatureDeath-largeworm | 1.98 -> 1.15 | -14.07 -> -18.79 | 0.7648 -> 0.4442 |
| creature-death | creatureDeath-broodmaw | 1.69 -> 1.15 | -15.45 -> -18.80 | 0.9684 -> 0.6590 |
| creature-death | creatureDeath-broodmite | 1.18 -> 1.15 | -18.57 -> -18.79 | 0.4564 -> 0.4448 |
| creature-death | creatureDeath-splitwing | 1.79 -> 1.15 | -14.95 -> -18.79 | 0.7658 -> 0.4920 |
| creature-death | creatureDeath-splitling | 2.16 -> 1.15 | -13.32 -> -18.79 | 0.6972 -> 0.3712 |
| creature-death | creatureDeath-hexmage, creatureDeath-summoner, creatureDeath-minion, creatureDeath | 0.99 -> 1.15 | -20.10 -> -18.80 | 0.3477 -> 0.4039 |
| player | playerHurt | 1.08 -> 1.08 | -19.80 -> -19.80 | 0.9631 -> 0.9631 |
| player | playerDeath | 1.11 -> 1.11 | -19.16 -> -19.16 | 0.9838 -> 0.9838 |
| pickup | goldPickup | 0.80 -> 0.80 | -22.64 -> -22.64 | 0.7307 -> 0.7307 |
| pickup | flaskCollect | 0.83 -> 0.83 | -22.45 -> -22.45 | 0.7405 -> 0.7405 |
| pickup | flaskPour | 0.78 -> 0.78 | -22.68 -> -22.68 | 0.6961 -> 0.6961 |
| pickup | flaskThrow | 0.77 -> 0.77 | -22.47 -> -22.47 | 0.5996 -> 0.5996 |
| material | impact-water | 1.05 -> 1.05 | -22.86 -> -22.86 | 0.9475 -> 0.9475 |
| material | impact-fire | 0.39 -> 0.74 | -28.18 -> -22.62 | 0.1708 -> 0.3241 |
| material | impact-acid-rock, impact-acid-sand, impact-acid-corpse, impact-acid-topsoil, impact-acid-sandstone, impact-acid-denseRock, impact-acid-volcanicRock, impact-acid-permafrost, impact-acid-coal, impact-acid-wood | 0.86 -> 0.86 | -22.56 -> -22.56 | 0.7590 -> 0.7590 |
| material | impact-lava-water | 0.76 -> 0.76 | -22.77 -> -22.77 | 0.4262 -> 0.4262 |
| material | impact-rock | 0.81 -> 0.81 | -22.43 -> -22.43 | 0.7264 -> 0.7264 |
| material | impact-sand | 0.84 -> 0.84 | -22.40 -> -22.40 | 0.7560 -> 0.7560 |
| material | impact-lava | 0.85 -> 0.85 | -22.49 -> -22.49 | 0.7590 -> 0.7590 |
| material | materialContact | 1.00 -> 1.00 | -22.41 -> -22.41 | 0.1975 -> 0.1975 |
| explosion-low | explosionLow | 1.08 -> 1.08 | -19.66 -> -19.66 | 0.9637 -> 0.9637 |
| explosion-medium | explosionMedium | 1.67 -> 1.67 | -15.56 -> -15.56 | 0.6641 -> 0.6641 |
| explosion-high | explosionHigh | 2.03 -> 2.03 | -13.86 -> -13.86 | 0.8136 -> 0.8136 |
