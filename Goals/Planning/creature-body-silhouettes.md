---
id: creature-body-silhouettes
title: Give each creature species its own body shape
status: planning
priority: 44
complexity: 5
track: noita
depends: [creature-roster-breadth]
blocked-by: []
areas: [rendering, entities]
runner: claude
---

## Why
Creatures are drawn as near-solid rectangles, so species with the same footprint differ only by colour and biomes read alike.

## Scope
Original per-species pixel masks inside the existing body footprint, drawn the same way by the app renderer and the CPU fixture renderer. Presentation only: collision, stats and palette colours do not change.

## Acceptance
- A test shows no two species have the same idle mask and footprint.
- App renderer and fixture renderer draw the same mask for every species.
- Simulation digests are unchanged.
- A gallery capture of every species is opened and checked, with its MP4 path in the QA evidence.
