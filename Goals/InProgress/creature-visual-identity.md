---
id: creature-visual-identity
title: Per-species silhouettes, palettes, and hit feedback
status: inprogress
priority: 41
track: noita
depends: [creature-species-framework]
blocked-by: []
areas: [renderer]
---

## Why
Every Noirpx creature is the same red rectangle, so the player cannot read species, threat, or state at a glance. Noita's silhouettes and palettes carry most of its creature variety.

## Scope
Render each species from a small body mask and palette keyed by the catalog, with idle/move/attack animation frames, a hit flash, a wind-up telegraph, and a death burst or corpse color. Keep rendering a pure function of published session state; do not mutate the world. Reuse the existing capture path for proof images.

## Acceptance
- No two species share both silhouette and palette; a fixed-seed capture shows a gallery of at least six visually distinct species. - Idle, movement, attack wind-up, and hit frames are distinguishable for each animated species. - Rendering the same state twice is byte-identical and does not change the snapshot digest. - Capture tests assert creature pixels in expected regions and that no creature draw crosses the viewport clip.
