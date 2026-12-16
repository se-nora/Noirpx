---
id: pointer-cell-follows-camera
title: Keep held paint and the hover label on the cell under a still pointer
status: planning
priority: 24
complexity: 4
track: noita
depends: [brush-radius-preview]
blocked-by: []
areas: [app-host, hud]
runner: claude
---

## Why

When the camera scrolls under a still pointer, the brush outline moves to the
new cell, but held paint keeps landing on the old cell and the hover label keeps
naming it: `hoverCell` and `heldInput.paintCell` are refreshed only by pointer
events. The ring and the painted cells can then disagree mid-stroke.

## Scope

- Each world frame, recompute the paint cell and the hover cell from the stored
  pointer location and that frame's viewport (the outline already does this), on
  macOS, and on iOS while a touch is down.
- Paint, blast and cast targets then follow the camera without new input. No
  change to the simulation, its commands or the tick order.
- While planning, decide whether to also fix the hover label over the open
  material picker: it reads "Empty", apparently the world cell under the panel.

## Acceptance

- A headless check walks with paint held and a still pointer, and shows the
  painted cells and the hover label tracking the ring.
