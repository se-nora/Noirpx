---
id: shot-trails-leave-material
title: Shots with a declared trail leave it behind
status: todo
priority: 40
epic: spells-and-wands
depends: [spell-carrier-copy-cap]
blocked-by: []
areas: [spells, sim-rules, entities, sandbox-scenarios, game-presentation, docs-interfaces]
runner: claude
complexity: 5
refinement-costs: 4.56
refinement-costs-architect: 2.04
refinement-costs-manager: 2.52
---

## Why

`lava_lob`, `blood_boil` and `steam_cloud` declare `.leavesTrail` with a secondary
material (fire, fire, water), and `docs/interfaces/spells-crafting.md` lists the
flag as placing it along the path. In play nothing happens: the simulation never
reads `secondaryMaterial`, and the only code that places it, `rayCommands` in
`Sources/GamePresentation/SpellCasting.swift`, has no caller. A shot that draws a
line of fire or water across the cave is basic Noita-like spellcraft (PLAN.md,
Spellcraft and Living material world).

Depends on `spell-carrier-copy-cap`: without it, stacked `multicast` makes
thousands of shots, and as many trails.

## Scope

Build the mechanism once, so `oil-trail-modifier` only has to set the material:
the trail material comes from the blueprint (`secondaryMaterial` and `flags`
become settable), and the projectile entity captures it at spawn with its spawn
cell and a remaining-cell count.

- `Simulation.advanceProjectiles` collects trail cells from each shot's path and
  writes them after the projectile loop, before payload spawns and impact
  footprints, directly (not through the spell command queue and its cap), in
  projectile order then path order, without RNG.
- A cell is written only if it is empty, in an active resident chunk, outside
  the player's body and not the hit cell. Skipped cells are not made up later.
- Cap: 24 written cells per shot, every path cell (no gaps). No trail closer
  than 6 cells (Chebyshev) to the spawn cell, so casting does not burn the
  caster. From the arc, `lava_lob` should then lay only a few cells.
- Bounces share one cap. A piercing shot writes only empty cells. Carriers,
  released payloads and copies each trail by their own blueprint, with their own
  cap and start distance. Digging shots leave no trail.
- What the trails do, under today's material rules: fire hangs in the air,
  lights flammables beside it and burns a creature that enters it; water falls
  and puts out burning wood, pitch and other fuel. Water does not put out
  `.fire` cells, and this goal does not change material rules.
- Hanging fire stops a later non-piercing shot. Accept and document it.
- Falling water may hit its own `steam_cloud` shot when fired downward. Test
  it; if it happens, the trail must not cut the shot short.
- Delete the dead ray-cast path, after checking callers again:
  `SpellCasting.swift`, `WandRay`, `WandBudget`, `WandCastProgress`, their tests,
  and the then unread blueprint field `budgetPerTick`. `WandMaterials` stays.
- Correct `docs/interfaces/spells-crafting.md` and the "ray-cast" wording in
  PLAN.md.
- Bump `SaveCodec.rulesVersion`. In-flight shots are not saved, so the save
  layout does not change.

Out of scope: new spells, modifiers or recipes; the impact footprint; homing;
glow or particle effects; creature trails (`creature-material-trails`); damage
or mana tuning; burning oil hurting anyone (`burning-liquids-hurt`).

## Acceptance

- [ ] Each of the three spells leaves its material on previously empty path
      cells: at most 24, none closer than 6 cells to the spawn cell, none in the
      hit cell.
- [ ] A shot without the flag and a digging shot write no trail. No trail cell
      enters the player's body or an inactive chunk.
- [ ] A fire trail ignites a flammable beside the path that the impact does not
      reach.
- [ ] A `steam_cloud` trail puts out burning wood or pitch below its path, away
      from the impact.
- [ ] A creature in a fire trail takes fire damage.
- [ ] A caster standing on flat ground loses no health for level, 45-degree and
      straight-up casts of each spell.
- [ ] A `steam_cloud` fired straight down still reaches the floor.
- [ ] A bouncing shot stays within one cap; a released payload gets its own.
- [ ] Two runs with the same seed give the same digest, a streamed trail
      survives eviction and reload, and `rulesVersion` is bumped.
- [ ] `## Result` reports tick cost with 9 trailing shots against the 8 ms
      budget, and what repeated water trails leave acting.
- [ ] None of the dead helpers, types or `budgetPerTick` remains; docs match.
- [ ] A new time-boxed showcase scenario shows a fire trail igniting something
      and a water trail putting something out; its fingerprint is committed.

No test here needs a generated world.

## Result

Written at delivery.
