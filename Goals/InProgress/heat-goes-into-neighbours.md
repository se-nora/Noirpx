---
id: heat-goes-into-neighbours
title: Give a cell's heat to the materials it touches before the surroundings
status: inprogress
priority: 30
complexity: 7
epic: materials
depends: [material-thermal-model]
blocked-by: []
areas: [sim-rules]
runner: claude
---

## Why

Owner (2027-01-01): steam that condenses on rock or on other materials does not seem to lose its heat to
them; every material should take part in heat, condensation included. Serves PLAN.md pillar 1.

The thermal model (0.489.0) does conduct into every non-empty material, and condensation does cost latent
heat, but most of that heat vanishes. In a turn of the heat exchange pass a cell gives heat in two ways
(`ThermalExchangeRules`):

- to each neighbour, at most the smaller conductivity: 1 unit for steam beside anything, 2 for rock;
- to the surroundings, its `ambientLoss` whatever it touches: up to 8 for steam, up to 64 for rock.

So condensing steam with one rock face gives the rock about 1 unit in 9, and the rock drops what it gets
at once. The loss goes to no cell, even deep inside solid rock.

Measured (2027-01-01, painted steam at 250 °C sealed inside rock at 20 °C, walls of the named material,
4,000 ticks). One steam cell gives 2,850 units until it is water. Peak wall temperature:

| Wall | Pocket | Peak | All condensed at tick |
|---|---|---|---|
| rock, sand, gold | 1 x 1 | 20.25 °C | 952 |
| rock | 4 x 4 | 20.25 °C | 1,292 |
| wood | 1 x 1 | 21.3 °C | 952 |

The tick is the same for every wall, so what steam touches does not change how fast it condenses.

The hover label now shows temperatures, so the player can see this.

## Scope

- Heat that leaves a cell through a face with a material goes into that material, at a rate at which a
  condensing cloud visibly warms what it condenses on. Only faces to empty cells lead to the surroundings.
- One rule for every material and every phase change, not a special case for steam and rock. The same
  applies the other way: a cold cell takes its heat from what it touches.
- The refinement decides how heat leaves the world from a body without open faces (today the rock's own
  loss). Whatever stays must be slow enough that a warmed wall is readable, and must be stated as a rule
  in the docs. Retune conductivities and losses in `ThermalProperties` rather than adding exceptions; check
  whether `reheatTransfer` is still needed.
- New gases and liquids from the material rosters follow the same rule through their rows.
- Update "Heat" in PLAN.md and docs/interfaces/materials-reactions.md; bump the digest and rules versions as
  docs/interfaces/save-format.md asks.

Out of scope: steam taking up more room than water (`gas-liquid-phase-change`), the player's body heat
(`player-body-temperature`), melting rock.

## Acceptance

- Steam sealed in rock: the energy the rock takes up, summed over the turns until the last steam has
  condensed, is at least half of what the steam gave. The Result gives the figure before and after.
- The same test runs for every non-empty material that can hold steam, looped over the catalog: each one's
  temperature rises while steam condenses on it. Materials that change phase or ignite are checked by energy.
- For scale: condensing one steam cell gives 450 units, which is 14 °C in one rock cell.
- Steam in a cool rock chamber still condenses, and a warmed wall returns to its ambient temperature in a
  bounded time that the Result states.
- Steam trapped beside lava still does not flicker between steam and water; no cell oscillates in the
  long-run tests at every ambient temperature.
- Closed boxes without ambient exchange keep their energy; worlds at rest do no thermal work.
- Unlit wood beside steam still does not ignite.
- The Result lists how these changed, before and after: time for lava to crust on rock, time for ice on rock
  to melt at 20 °C and -5 °C, time for a steam cloud to condense.
- `SimBenchmark` thermal scenes: CPU instructions before and after are in the Result; exchange caps hold.
- Showcase scenario: a steam cloud condenses under a rock ceiling and the published temperatures of the
  ceiling cells rise and fall again; its MP4 is part of the QA evidence.

## Result
