---
id: ragdoll-render-layer
title: Sub-pixel witch raster lit by the light map
status: inprogress
priority: 9
complexity: 2
track: noita
depends: [ragdoll-witch-raster, player-mark-single-draw, ragdoll-witch-cutover]
blocked-by: []
areas: [rendering]
runner: claude
group: ragdoll-render-layer
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation): the flat player block becomes a witch with a hat, a body,
legs and a wand, drawn at 4 sub-pixels per cell and lit like the cave around her.

## Scope

Parent umbrella goal. Sub-goals deliver:

- `ragdoll-witch-raster`: the witch rasterised from posed joints into a small buffer, not yet drawn in game.
- `player-mark-single-draw`: one shared definition of today's player block and hazard marks, no pixel change.
- `ragdoll-witch-cutover`: the app and the captures draw the witch and the flat block is removed, in one merge.

Rule across the sub-goals: no merge may leave the player undrawn or drawn twice, and the app and the captures
never show different players.

Closing pass after the sub-goals: nothing left over from the split (dead block code, duplicated sprite or mark
logic), and the interface docs describe the sprite layer and its place in the draw order.

## Acceptance

- All three sub-goals are merged.
- `grep -rn e6e2b4 Sources` finds nothing.
- `docs/interfaces/` describes the sprite buffer, the draw order and the one function for blended witch joints.

## Non-goals

Detached hat and wand (`ragdoll-attachments`), wand light and body shadow (`ragdoll-lighting`), death collapse
(`ragdoll-death-takeover`).
