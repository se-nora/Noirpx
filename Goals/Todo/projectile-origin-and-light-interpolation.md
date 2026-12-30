---
id: projectile-origin-and-light-interpolation
title: Keep the player and creature lights with their drawn sprites
status: todo
priority: 50
complexity: 3
epic: graphics
depends: [entity-render-interpolation]
blocked-by: []
areas: [rendering]
runner: claude
refinement-costs: 2.19
refinement-costs-architect: 0.84
refinement-costs-manager: 1.22
refinement-costs-po: 0.13
---

## Why

PLAN.md, pillar 5 (a readable picture): sprites glide between ticks, but the
emberwing light and the player light stay at the current tick's position
(`computeLightSources` in `RenderFrameBuilder`), so a light leads its owner.
Only the wand light is blended today (`WandLight`).

## Scope

- Extend `RenderFrame.drawnLightSources(previous:alpha:)`: match the player
  light (id 0) and creature lights by id and blend them with the same rounding
  and teleport limit as their sprites. It returns early when there is no wand
  light, so it needs restructuring.
- Never match emissive-cell lights by id: their ids are a running count.
- PLAN.md (entity interpolation rules) updated.

Out of scope: projectile spawn points (a new projectile drawing at its current
cell for its first tick is the documented rule), impact and explosion lights
(they do not move), debris and particles.

No showcase scenario: playback samples at tick boundaries, so it cannot show
between-tick positions.

## Acceptance

- At alpha 0.5 a moving emberwing's light is centred on its drawn sprite, and
  the player light is on the blended position used for the player.
- Both hold when there is no wand light.
- A spawned or teleported creature's light is at its current cell.
- At alpha 1 the output is byte-identical to before, and scenario fingerprints
  are unchanged.

## Result
