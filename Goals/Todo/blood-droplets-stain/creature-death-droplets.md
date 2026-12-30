---
id: creature-death-droplets
title: Part of a dead creature's blood flies as real droplets
status: todo
priority: 38
complexity: 6
epic: materials
depends: [particle-purpose-cleanup]
blocked-by: []
areas: [sim-rules, entities, persistence-core, rendering]
runner: claude
group: blood-droplets-stain
---

## Why

Owner rule (2026-12-29): particles are welcome, but each one must have a purpose and an effect in the world.
Today the blood specks around a death are invented by the renderer and redrawn without moving, while
the real blood appears as a still pile. Serves PLAN.md pillars 1 and 6.

## Scope

- In the death loop of `CreatureTick.advance` (over `deathIndices`, where `enqueueRemains` is called),
  half of the fluid cells that `CreatureRemains.layout` placed, rounded up, become droplets: the first
  ones in layout order. A droplet starts in its remains cell, which is then not painted. The other
  fluid, corpse and bone cells are painted as today. Total fluid per death is unchanged, and the
  material is the species' `deathFluid` (blood, oil or slime). Do not use `diedThisTick`: the
  loop already knows its deaths, and the flag stays true until creature-died-flag-one-tick lands.
- Carrier: a debris particle with a new `DebrisOrigin.bled` (raw value 2), so flight, rest,
  conservation, holding in frozen chunks, saving and drawing are reused. `MaterialThrow` does not
  fit: it lifts cells already in the grid.
- Own cap `maxLiveBledDebris` = 64, beside 512 explosion and 64 thrown, 640 in all. At the cap, and
  where `acceptsWrite` refuses the cell, the fluid takes today's path through `enqueueRemains`.
- Velocity by a salted hash over cell, tick and creature id, not `nextRandom()`: x 128 to 384 Q8, y 128
  to 384 Q8 upward; the first droplet's side is rolled and the rest alternate. At debris gravity
  (128) that is about 1 to 9 cells sideways on level ground.
- Update every consumer of the origins and of the 576 limit: `DebrisState.firstInvalidId` and its
  material rule (`.bled` accepts exactly the materials some species has as `deathFluid`),
  `maxLiveDebrisOfAllOrigins`, both save codecs and their size limits, the surface-search bound, and
  `docs/interfaces/debris-particles.md` and `save-format.md`.
- Bump `rulesVersion`, `runFormatVersion` and `StreamedRunCodec.formatVersion` by one; `digestVersion`
  stays, because the snapshot digest covers nothing new. No migration code. Re-record moved goldens and scenario fingerprints and list them.
- Remove the draw-only death-blood emitter: the block in `RenderFrameBuilder.computeParticleEmitters`,
  the `.blood` emitter type, its `ParticlePass` case and tests. The goal that removes the
  last emitter producer (this one, blast-sparks-ignite or projectile-impact-light-publication) also
  removes `RenderParticleEmitter` and the emitter half of `ParticlePass`.
- Out of scope: stains (terrain-fluid-stains), blood from wounds.

## Acceptance

- For each species: fluid cells in the grid plus droplets in flight equal the count the death placed
  before this change, until another rule consumes them. A species with no fluid throws nothing.
- An emberwing throws oil, a slimeskimmer slime, the others blood.
- 40 deaths in one tick never exceed 64 live droplets, lose no fluid, and leave the explosion and
  thrown caps untouched.
- Deaths in a cave run and in a streamed run both throw droplets. Same-seed replay is identical, and
  each run saved with droplets in flight ends in the same state as the uninterrupted run.
- `nextRandom()` is not drawn by droplets.
- A frame with a death publishes no `.blood` emitter; droplets are drawn in their real cells.
- The `debris` pass with all 640 particles live is measured and recorded in the Result, and the tick
  stays within PLAN.md's 8 ms P95 (local figures).
- Showcase: a kill whose droplets visibly fly and land; its MP4 path is part of the QA evidence.

## Result
