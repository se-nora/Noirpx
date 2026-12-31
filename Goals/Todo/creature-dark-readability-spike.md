---
id: creature-dark-readability-spike
title: Choose how creatures stand out in the dark
status: todo
priority: 34
complexity: 5
epic: graphics
depends: [creature-figures]
blocked-by: []
areas: [rendering]
runner: claude
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation): a resting creature nearly
vanishes in a dark cave, a dark streamed run or an unlit gallery chamber, so a
player can walk into one unseen. How creatures should stand out is the project
owner's call.

## Scope

- Compare the block sprites (commit 9f5055df8), the shipping figures, a light rim,
  lighter tones and a small eye glow.
- Coordinate the look with `witch-silhouette-spike`, so that the witch and the
  creatures do not get two different answers.
- No shipping value changes.

## Acceptance

- `docs/comparisons/creature-dark-readability-spike/index.html` compares every
  option on the same seed, tick and camera, at the game's default zoom.
- The scenes are a dark Cave Run, a streamed run and an unlit gallery chamber.
- Each option states its measured contrast against the background and the rock.
- One wind-up and one death are captured in a streamed run.
- Labelled overview PNGs sit beside the page, and `## Result` ends with the
  owner's question and a recommendation.
- No shipping constant, golden or fingerprint changes.

## Result

Not started.
