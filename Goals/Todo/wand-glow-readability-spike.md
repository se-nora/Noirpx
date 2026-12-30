---
id: wand-glow-readability-spike
title: Choose how strongly the wand glow shows
status: todo
priority: 30
complexity: 4
epic: graphics
depends: [ragdoll-wand-light]
blocked-by: []
areas: [rendering]
runner: claude
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation): the wand light passes its contrast figure but is faint at game
zoom and looks green on green backgrounds.

## Scope

Compare the shipping wand light (`Sources/GamePresentation/WandLight.swift`) with 2-3 options for intensity, radius
and hue. No shipping value changes.

## Acceptance

- `docs/comparisons/wand-glow-readability-spike/index.html` compares no wand light, the shipping light and every
  option on the same seed, tick and camera.
- The scenes are a Cave Run, a streamed run and a side wall, at ambient 0.15 and the game's default zoom.
- Each option states its blue minus red light factor near the tip and the measured colour change on the green
  background and on rock.
- Labelled overview PNGs sit beside the page, and `## Result` ends with the owner's question and a recommendation.
- No shipping constant, golden or fingerprint changes.
