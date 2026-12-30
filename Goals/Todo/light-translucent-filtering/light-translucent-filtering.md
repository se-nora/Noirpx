---
id: light-translucent-filtering
title: Light filtering, refraction, and falloff through translucent materials
status: todo
priority: 30
complexity: 9
epic: graphics
depends: [light-material-tint, light-water-glint, light-ray-tracing-spike]
blocked-by: []
areas: [rendering, renderer]
group: light-translucent-filtering
runner: claude
refinement-costs: 1.85
refinement-costs-architect: 0.79
refinement-costs-manager: 0.93
refinement-costs-po: 0.13
---

## Why

Light should show what it passes through (PLAN.md pillars "Living material
world" and "Readable, atmospheric presentation"): tinted by the material, bent
and reflected at its boundaries, and falling off at a rate that depends on it.

## Sub-goals

- `light-material-tint`: per-material colour filtering (Beer-Lambert). Per
  material falloff comes from the depth table of
  `surface-light-penetration-soft-shadows`.
- `light-water-glint`: a surface glint that approximates Fresnel reflection.

Both are specified and dispatchable without the decision below.

## Open decision (owner: Nora)

Refraction and ray-traced reflection are not specified yet. Lighting is a
per-texel gather: a straight grid walk from each point light to each texel. A
ray that bends or bounces cannot be solved that way; it needs rays traced
forward from a directional or cone light, and the game has neither (no sun, no
flashlight; every light is a point light). This idea limits refraction to such
lights.

Which should it be?

- **A (recommended):** park refraction and true reflection until a directional
  light exists. Colour filtering and the water glint ship now.
- **B:** add a player flashlight, then build forward-traced refraction and
  reflection. A new gameplay feature plus a new lighting pass (complexity 8-9),
  with risks of flickering caustics and of CPU/GPU results that only agree
  within a tolerance.
- **C:** replace refraction with a cosmetic water shimmer in
  `material-visual-states`. Light does not actually bend.

A refinement pass on this file reads the answer from the feedback log. Without
an answer there, it ends BLOCKED with this question and leaves the sub-goals as
they are. With an answer:

- A: move this file to `Goals/Blocked/` with a `blocked-by` entry
  `directional-light-source`, keeping the remaining scope.
- B: split a flashlight goal and a ray-tracing goal into `Goals/Todo/`, and move
  this parent to `Goals/Todo/` depending on them.
- C: record the shimmer in `material-visual-states` (if no pass holds it) and
  move this parent to `Goals/Todo/` as an integration check of the sub-goals.

## Remaining scope

### Refraction (Snell's law, discrete grid)

- At each material boundary light bends: `n1 sin θ1 = n2 sin θ2`.
- Materials define an index of refraction: air 1.0, water 1.33, glass 1.5,
  diamond 2.4 (glass and diamond do not exist as materials).
- Rays are tracked as angle and position, with 8 or 16 directions and the
  refracted angle snapped to the nearest one.
- Applies only to directional sources (sun, flashlights), not ambient or point
  lights.
- Ray count per source and steps per ray are bounded.

### Reflection (Fresnel, optional)

- At a boundary a portion of the light reflects, increasing at grazing angles.
- The reflected ray continues with `color × reflection tint × Fresnel factor`.

## Acceptance

For the remaining scope, once it has a light source that can show it:

- A ray entering water at 45° bends toward the normal (about 32°).
- A ray leaving water bends away from the normal.
- Reflected light is visible at shallow angles on a water surface.
- The same snapshot, camera, and lights give the same light paths.
- All parameters come from a per-material table; light code has no material
  checks.
