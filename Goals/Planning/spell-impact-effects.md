---
id: spell-impact-effects
title: Ice and water impacts take heat away, and every spell impact has a purpose
status: planning
priority: 39
complexity: 6
track: noita
depends: [projectile-impact-light-publication]
blocked-by: [owner decides whether ice shards freeze water and harden lava]
areas: [sim-rules, spells]
runner: claude
---

## Why

Owner rule (2026-12-29): effects are welcome, but none may be without a purpose. A magic effect gives
light, adds heat, takes heat away or does whatever fits its type. Most impacts already do. Ice does
not: `IceBehavior` melts next to a hot cell without taking any heat from it, so an ice shard cannot
put out a fire or cool lava. Water barely does: `FireBehavior` turns water to steam and burns on.
Serves PLAN.md pillars 1 and 2.

## Purpose per spell

"Today" is what the code does (`RecipeRegistry`, `Simulation.advanceProjectiles`, the material
behaviours). Every footprint replaces the cells it covers, except indestructible ones. "Light" comes
from projectile-impact-light-publication.

| Spell | Impact today | Purpose | Work here |
|---|---|---|---|
| firebolt | 3x3 fire; spreads to flammable cells, melts ice, boils water | gives heat, ignites, light | test |
| lava_lob | 3x3 lava and 4 fire cells; heats, ignites, boils water | gives heat, ignites, light | test |
| blood_boil | 3x3 blood and 4 fire cells; blood is flammable and burns | gives heat, ignites, light | test |
| steam_cloud | 13 steam cells, heat 1000; melts ice, condenses to water | gives heat, leaves water | test |
| ice_shard | column of 5 ice; takes no heat | takes heat away, freezes | **chill** |
| waterjet | column of 5 water; fire boils it and burns on | puts out fire, wets | **douse** |
| acid_spray | ring of 8 acid; dissolves corrodible cells | dissolves matter | test |
| golden_touch | row of 7 gold | makes gold | test |
| magic_missile | 1 magic liquid cell; changes its neighbours' material, then is used up | transmutes, light | test |
| bomb, gunpowder_blast | blast, radius 4, power 140 | breaks terrain, heats neighbours, light | none, tested today |
| dig_bolt | digs in flight; nothing where it stops | digs | none, shows no impact effect |

The modifier spells have no projectile of their own and never hit anything.

## Scope

- Add one optional field to `ProjectileBlueprint`, `impactCooling`, naming one of two cases: `chill`
  (ice_shard) and `douse` (waterjet). The simulation reads the field, never a spell id.
- Apply it once, in `advanceProjectiles`, before the footprint is placed, to every cell in the world
  within the radius (`dx² + dy² <= r²`) of the impact cell, in fixed row order, without random draws.

| Cell | chill, radius 3 | douse, radius 2 |
|---|---|---|
| fire | becomes empty | becomes empty |
| flammable, burning or heated | stops burning, heat 0, `burnElapsed` kept | the same |
| lava | loses 15,000 heat; at 15,000 or less becomes `solid` | unchanged |
| water | becomes ice | unchanged |
| steam | becomes water | unchanged |
| anything else | unchanged | unchanged |

- Fresh lava holds 30,000 heat, so two ice shards harden it. These are first values, kept as named
  constants in one place. (Default, for the owner to confirm: ice freezes water and hardens lava.)
- Do not write heat 0 to "anything else": slime and magic liquid keep their turn count in `heat`.
- Walls do not block the cooling; the radius is small and cold passes through matter.
- Bump `SaveCodec.rulesVersion` and `SimulationSnapshot.digestVersion` as `docs/interfaces/save-format.md`
  asks for a rule change. No migration code. Re-record only the goldens and scenario fingerprints that
  move, and list them with the reason.
- Put the purpose table in `docs/interfaces/spells-crafting.md` and the cooling rule in
  `docs/interfaces/materials-reactions.md`.

**Out of scope:** general heat conduction and phase changes (material-thermal-model), wet and frozen
creatures (material-stains-and-coatings, creature-knockouts-and-freezing), blast sparks
(blast-sparks-ignite), dig_bolt's terrain tiers (digging-bolt-terrain-tiers), homing and trails (flags
that no code acts on today), new draw-only particles.

## Acceptance

- One test per table row marked "test", "chill" or "douse" fires the real spell and shows its purpose
  in the world: heat or ignition, dissolved rock, gold, a changed material, or cooling.
- A test loops over the registry: every spell that can hit something has a footprint, a blast,
  digging or `impactCooling`, so a new spell without a purpose fails.
- Ice shard: burning wood within 3 cells is out on the impact tick and a burning cell 4 cells away
  still burns; one shard lowers fresh lava by 15,000 heat, a second makes it `solid`; water within
  reach is ice.
- Waterjet: fire and burning wood within 2 cells are out on the impact tick; lava and water cells
  outside its footprint are unchanged by the douse.
- Slime and magic liquid within the radius keep their thermal state; indestructible cells are
  unchanged; an impact at a world or chunk edge is safe.
- The number of water, ice and steam cells together is the same before and after a chill, before the
  footprint is placed.
- Same-seed replay is identical, and a run saved and restored after a chill continues with the same
  digests as the uninterrupted run.
- The `projectiles` pass is measured with 32 ice shards hitting in one tick, against the 8 ms p95 tick
  budget (local Mac figures only, not iPhone evidence).
- Showcase: a firebolt sets a wooden beam alight, an ice shard puts it out, and two ice shards harden
  a small lava pool. A test pins each of these events inside the time box. Its MP4 path is part of the
  QA evidence.
- `scripts/checks.sh --full` passes.

## Result
