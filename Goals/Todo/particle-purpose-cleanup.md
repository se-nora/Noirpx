---
id: particle-purpose-cleanup
title: Remove the invented debris specks
status: todo
priority: 36
complexity: 3
epic: graphics
depends: []
blocked-by: []
areas: [rendering]
runner: claude
---

## Why

Owner rule (2026-12-29): particles are welcome, but each one must have a purpose and an effect in the world.
`ParticlePass` draws an invented speck for flying debris: a 3x3 quad about 4 to 15 cells to the
right of the real cell, at a random angle that ignores the cell's velocity, during roughly the
first half of its flight. It corresponds to nothing in the world. Serves PLAN.md pillar 6.

## Scope

- Record the rule in PLAN.md (pillar 6 and "Consequential decisions"): every effect and particle
  on screen has a purpose: it gives light, gives or takes heat, ignites, stains or otherwise affects
  the world, as fits its type. An effect without one is given one, not removed, unless it shows
  nothing real (the invented debris specks). Rendering never mutates the world, so anything that
  changes the world lives in `SimulationCore`.
- Remove the `.debris` emitter from `RenderFrameBuilder.computeParticleEmitters` and its case in
  `ParticlePass`. The debris cell itself stays drawn from `frame.debris`.
- Replace the `.debris` emitter assertion in `OverlayColorTests`; the debris pixel assertions stay.
- Out of scope: the blast-flash emitter (blast-sparks-ignite), the death-blood emitter
  (blood-droplets-stain), the spell-impact emitter (projectile-impact-light-publication).

## Acceptance

- PLAN.md states the rule.
- A headless test renders a frame with flying explosion and thrown debris, no active blast flash
  and no death: the particle layer's opaque pixels are exactly the debris cells inside the viewport.
- A frame with debris publishes no `.debris` emitter.
- Snapshot digests and `Tests/ScenarioFingerprints` are unchanged.
- Showcase: a blast scenario in which, once the flash has faded (12 ticks), only real debris cells
  fly; its MP4 path is part of the QA evidence.

## Result
