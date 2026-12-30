---
id: player-breath-and-drowning
title: Give the player limited breath under liquid
status: planning
priority: 44
track: noita
depends: [character-liquid-buoyancy, player-harm-step, streamed-run-harm-rules]
blocked-by: []
areas: [sim-rules, player, streaming, persistence-core, hud]
runner: claude
---

## Why

Liquid is a large part of the world (flooded biomes, lava and acid pools), and
once the player can sink and swim, staying under costs nothing. An air supply
makes water a hazard to plan around, as in the genre.

## Scope

- The head is under liquid when every cell of the top two body rows is a
  material with `isLiquid`. Reuse the cell-counting helper that
  `character-liquid-buoyancy` adds.
- `PlayerVitals` holds an integer breath value and applies the rule in the step
  that reads what she stands in, so both runs share it.
- First values as named constants, not playtested: 600 ticks of breath; drains 1
  per tick under liquid; refills 10 per tick otherwise; at zero, 5 health every
  30 ticks, with its own damage cause.
- Drowning follows the harm step's sanctuary rule like any other harm.
- Death by drowning uses the existing death screen and run end.
- While breath is not full, the HUD shows a line or meter with what is left.
  Add its `UICatalog` entry.
- Breath is saved in both run save formats. Bump `SaveCodec.rulesVersion`.
- Showcase: a new scenario in which the player sinks into a deep pool, the meter
  runs out, she takes damage, swims up and the meter refills. Start it with low
  breath if that keeps the time box short.

Out of scope: creatures drowning, suffocation in gas or buried in solids, perks
or items against drowning, new sounds or poses, any change to liquid movement or
contact damage.

## Acceptance

- [ ] With the head under liquid for 600 ticks breath reaches zero and health is
      unchanged; after that 5 health is lost every 30 ticks.
- [ ] With the top two rows only partly liquid, or with only the legs under,
      breath does not drain.
- [ ] Each material with `isLiquid` drains breath. The test loops over
      `Material.allCases`; steam and sand do not.
- [ ] Out of the liquid, breath is full again after 60 ticks.
- [ ] A test in each run drains breath and takes drowning damage, and death
      ends the run with the drowning cause.
- [ ] Save and load under water continues with the same breath and the same
      next damage tick, in both runs.
- [ ] The HUD shows the meter only while breath is not full, and its catalog
      picture exists.
- [ ] The showcase scenario shows drain, damage and refill within its time box.
