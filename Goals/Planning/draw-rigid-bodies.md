---
id: draw-rigid-bodies
title: Draw rigid bodies
status: planning
priority: 41
track: noita
depends: []
blocked-by: []
areas: [rendering, renderer, sandbox-scenarios]
runner: claude
---

## Why

Rigid bodies fall, collide and are thrown by blasts, but nothing draws them.
`RenderFrameBuilder.make` takes `rigidBodySnapshots` and never reads it, and
`RenderFrame` has no field for them. No real run spawns a body yet, so nobody
has noticed. Open work on kicking (`player-kick`), buoyancy
(`rigid-body-buoyancy`) and the falling debris shower
(`world-dynamic-events-debris`) would act on invisible objects.

## Scope

- `RenderFrame` carries the bodies of the snapshot, built by
  `RenderFrameBuilder`.
- The Metal renderer and the CPU path used by headless captures and videos both
  draw each body as the `width` x `height` cell box that its collision uses, at
  its published position.
- One fixed stone-like colour, distinct from the empty background. Bodies are
  lit like terrain and do not glow. No material identity is added.
- Positions between ticks follow the rule other moving entities use.
- Showcase: a new scenario in which a few bodies of different sizes fall, land
  and are thrown by a painted blast. It needs a scenario input that spawns a
  body through `RigidBodyCommand.spawn`; add the smallest one that works.

Out of scope: rotation, textures, materials or contents, spawning bodies in real
runs (`world-dynamic-events-debris` does that for Cave Run), saving bodies,
barrels and other props, and any change to body physics.

## Acceptance

- [ ] A headless render of a lit scene with one 3 x 3 body at a known position
      shows the body colour over those cells and not over the cells around it.
- [ ] After the body moves, its old cells show the background again.
- [ ] A body outside the view, or partly outside it, renders without error and
      only its visible cells are drawn.
- [ ] A frame with no bodies is pixel-identical to the frame before this change.
- [ ] Simulation digests and all existing scenario fingerprints are unchanged.
- [ ] The showcase video shows the bodies falling, resting and being thrown, and
      a capture shows the macOS app drawing bodies too.
