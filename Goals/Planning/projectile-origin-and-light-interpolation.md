---
id: projectile-origin-and-light-interpolation
title: Keep projectile spawn points and entity lights with their drawn entities
status: planning
priority: 24
complexity: 5
track: noita
depends: [entity-render-interpolation]
blocked-by: []
areas: [rendering]
runner: claude
---

## Why

The projectile spawn point (the wand tip) and the lights of emberwings and of magic and explosion
emitters (`RenderFrameBuilder.computeLightSources`) stay at tick N while the sprites glide between
ticks, so a light trails or leads the thing it belongs to.

## Scope

- The spawn point and these lights use the same blended positions as the sprites they belong to.
- Out of scope: debris and particles, covered by particle-age-across-ticks.

## Acceptance

- At alpha 0.5 a moving emberwing's light is centred on its drawn sprite.
- At alpha 1 the output matches today's byte for byte.
- `scripts/checks.sh --full` passes.

## Result
