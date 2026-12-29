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
