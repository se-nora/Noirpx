---
id: audio-sfx-take-level-spread
title: Even out loudness between the takes of one sound-effect key
status: todo
priority: 30
complexity: 3
track: noita
depends: [audio-sfx-loudness-balance]
blocked-by: []
areas: [audio, assets, host]
group: audio
runner: claude
---

## Why

PLAN.md pillar 6 (presentation and feel). A key in
`AppleHost/Resources/Audio/AudioManifest.json` has one gain for all its takes,
so takes that differ in level still differ when played. The key gains balance
the groups and cannot narrow the distance between the takes of one key.

## Scope

An optional per-take gain, for the listed keys only. Keys whose loudest and
quietest take differ by more than 3 dB (take RMS over the louder half times
gain, from `python3 scripts/measure-sfx-levels.py`):

| key | take spread dB | quietest..loudest take dB |
|---|---|---|
| spellHit | 5.88 | -26.66..-20.78 |
| creatureHurt-smallworm | 4.11 | -23.69..-19.58 |
| impact-water | 3.60 | -24.85..-21.25 |
| impact-acid-rock | 3.60 | -24.94..-21.34 |
| impact-acid-sand | 3.60 | -24.94..-21.34 |
| impact-acid-corpse | 3.60 | -24.94..-21.34 |
| impact-acid-topsoil | 3.60 | -24.94..-21.34 |
| impact-acid-sandstone | 3.60 | -24.94..-21.34 |
| impact-acid-denseRock | 3.60 | -24.94..-21.34 |
| impact-acid-volcanicRock | 3.60 | -24.94..-21.34 |
| impact-acid-permafrost | 3.60 | -24.94..-21.34 |
| impact-acid-coal | 3.60 | -24.94..-21.34 |
| impact-acid-wood | 3.60 | -24.94..-21.34 |
| creatureDeath-smallworm | 3.06 | -22.16..-19.10 |

The ten `impact-acid-*` keys share one take set. The table and the per-take
gains come from `scripts/bundle-sfx-assets.sh`; the manifest is never edited by
hand. Non-goals: new takes, group key levels, bus or music levels.

All of these must apply the per-take gain: `scripts/measure-sfx-levels.py`,
`AppleHost/SoundCatalog.swift` and the take loader
`AppleHost/AudioAssetLoader.swift`.

## Acceptance

- `scripts/measure-sfx-levels.py` shows a take spread of at most 3 dB for every
  listed key, and no take's gain times peak is above 0.99.
- `SoundCatalogTests` cover the optional field and reject invalid values.
- The existing peer-group limits asserted in
  `AppleHostTests/SoundCatalogTests.swift` still pass. Lowering only the loud
  `spellHit` takes could push the key out of the wand group, which has about
  0.1 dB to spare.
- Judgement by ear is Nora's and is not claimed.

## Result
