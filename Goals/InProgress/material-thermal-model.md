---
id: material-thermal-model
title: Conduction, ambient temperature, and generic phase changes
status: inprogress
priority: 48
complexity: 10
runner: claude
epic: materials
depends: [material-property-catalog]
blocked-by: []
areas: [sim-rules]
---

## Why
Heat is a single number with two thresholds. Lava cools by one per turn regardless of surroundings, ice freezes water probabilistically, steam condenses at a fixed 50, and charring was removed. Noita materials melt, freeze, boil, and condense against per-material points and conduct heat to neighbours, which is what makes fire, ice, and lava read as one system.

## Scope
Add neighbor heat diffusion between occupied cells, per-band ambient temperature, and a generic phase state machine driven by the catalog's melting, freezing, boiling, and condensation points. Replace the hardcoded lava-to-solid, ice-to-water, steam-to-water, and `magicLiquid` cycles with that machine, keeping their current products and rates where already tested. Use hysteresis so a cell cannot oscillate between phases each tick, and cap heat transfers and phase changes per tick.

**One temperature scale that can express cold.** `ThermalCellState.heat` cannot: it is a `UInt16` whose
0 is the resting state of water, rock and ice alike, so ice holds no cold to give away. Its values are
not on one scale either: wood ignites at 80, steam starts at 1,000, lava's 30,000 is a countdown, and
slime and magic liquid count their turns in it. Conducting these numbers would light everything next
to steam.
- Replace `heat` with a signed temperature in every material. Store it relative to a fixed 20 °C, so an
  all-zero thermal state still means "at rest in a temperate cave" and the save codecs can keep leaving
  such cells out. Cells of other bands start at their band's ambient temperature.
- Convert ignition, melt, freeze, boil and condensation points, starting temperatures and explosion
  heating to that scale. Give slime and magic liquid a turn counter of their own.
- Ambient first values: 20 °C; Flooded Galleries 12, Frozen Vault -5, Ember Shafts 35. Empty cells hold
  no state and count as ambient. Ice brought into a warm cave therefore melts slowly.

**Heat is exchanged, never made up** (owner, 2026-12-29: ice freezes water and warms up by doing so;
it hardens lava only as far as that makes sense).
- What one cell loses, its neighbour gains, weighted by a heat capacity per material. Only ambient
  exchange, burning and explosions add or remove heat.
- Freezing, melting, boiling and condensing cost a fixed latent heat per material. A cell at its point
  gives or takes that amount before it changes; the partial progress is part of its thermal state.
- Ice freezes water only by taking heat from it, and warms by exactly that heat. Ice that passes its
  melting point becomes water. The rule that freezes water next to ice in every eighth column goes.
- Lava hardens only when enough heat has left it, whatever took the heat. A little ice on much lava
  melts and boils away and leaves lava. Keep today's tested rate as the anchor: ten boiled water cells
  harden one fresh lava cell.
- A burning cell cooled below its ignition point goes out, and a cooled fire cell disappears.

## Acceptance
- Heat conducts from lava into adjacent rock and water at a bounded rate, and a heat source under ice melts it through the generic machine. - Steam condenses below its threshold; water freezes next to ice in a cold band; lava solidifies when cooled instead of only by its own counter. - No cell oscillates between two phases across consecutive ticks in a long-run test. - Transfer and phase-change caps are enforced and benchmarked; replays are identical; digest and rules versions are bumped and documented.
- In a closed test box without ambient exchange, fire or blasts, total heat (latent heat included) is the same after 1,000 ticks.
- Ice next to water: the ice warms by the heat the water gives up. A small amount of ice in much 20 °C water melts without freezing it all; much cold ice freezes a little water.
- One ice cell on a fresh lava pool hardens no lava and ends as water or steam; enough ice hardens it, and the count matches the heat taken.
- An unlit wood cell next to steam does not ignite; slime and magic liquid behave as before the change.
- A world at rest at its ambient temperature changes no cell and does no thermal work beyond today's.
