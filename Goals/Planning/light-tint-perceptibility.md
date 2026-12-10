---
id: light-tint-perceptibility
title: A player can see the colour light picks up in water and lava
status: planning
priority: 35
track: noita
depends: [light-material-tint]
blocked-by: []
areas: [rendering]
---

## Why

`light-material-tint` filters light per material and measures the shift
(submerged sand B/R x1.099 on the CPU composite, x1.064 in the app), but by eye
the sand under a water pool reads darker olive-brown, not bluer: the in-game
ambient (0.15, uncoloured) and the yellow sand palette swallow a blue-filtered
light. The PLAN.md pillar "Readable, atmospheric presentation" asks that a
player can tell what a light passed through; the delivered effect is correct
but not yet readable.

## Scope

- Make the tint visible in the running macOS app on ordinary receivers (sand,
  rock) beneath water at the depths levels actually contain, without changing
  the light-material-tint water physics targets unless the owner rules
  otherwise.
- Candidates to compare in refinement: (a) ambient inside or under a translucent
  material takes that material's tint; (b) a stronger per-cell water T;
  (c) tint applied in the composite as a hue shift rather than a pure multiply;
  (d) a different ambient level. CPU and Metal stay in parity (2/255); untinted
  scenes stay byte-identical.
- Out of scope: refraction, scattering, caustics, new materials, and any change
  to SimulationCore, saves, replays, or the digest.

Open questions:

- Owner: may water tint be stronger than the realistic R/B 0.75 at 15 cells
  fixed by light-material-tint, or must readability come from ambient or
  composite changes only?
- Which perceptual measure and threshold count as "visible" (for example a hue
  angle or CIE dE between dry and submerged sand in an app capture at a named
  depth), so that the acceptance does not rest on judging by eye?
- Does the showcase video (ambient 0.5) need the same readability, or only the
  game?

## Acceptance

To be written by the refinement pass.

## Result

Written at delivery.
