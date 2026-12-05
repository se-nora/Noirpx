---
id: audio-material-sound-assets
title: Distinct sounds per material reaction
status: planning
priority: 60
track: noita
depends: [audio-material-contact, generate-audio-assets-mlx]
blocked-by: [generate-audio-assets-mlx]
areas: [audio, assets]
group: audio
---

## Why

PLAN.md pillar 6: only water and fire have their own contact sound; acid, lava,
rock and sand all play `material-contact`, so an acid hiss cannot be told from
anything else.

## Scope

- Convert and bundle the matching `generate-audio-assets-mlx` effects (for
  example `acid_sizzle`, `lava_bubble`, `steam_hiss`) in the app's audio format
  and map them as `impact-*` manifest entries.

## Acceptance

- Acid and lava contacts resolve to their own loadable assets.

## Result
