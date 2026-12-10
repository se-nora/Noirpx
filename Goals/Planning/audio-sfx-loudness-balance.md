---
id: audio-sfx-loudness-balance
title: Even out sound-effect loudness across keys
status: planning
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

PLAN.md pillar 6 (presentation and feel). Each key's gain in
`AudioManifest.json` is derived from take RMS and capped so no take peaks above
0.99. The cap leaves some keys well under their peers (`spellHit` is about
3.7 dB quieter than the cast it follows), and nobody has balanced the set by
ear.

## Scope

- Measure every one-shot key's played level and list the outliers.
- Adjust gains (or the peer levels) so related sounds sit together; confirm by
  listening.

Non-goals: new takes, new events, music mix.

## Acceptance

- A table of before and after levels per key.
- The audio test classes in `AppleHostTests` pass; no take clips.
