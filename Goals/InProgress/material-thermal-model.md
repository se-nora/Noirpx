---
id: material-thermal-model
title: Conduction, ambient temperature, and generic phase changes
status: inprogress
priority: 48
complexity: 9
runner: claude
track: noita
depends: [material-property-catalog]
blocked-by: []
areas: [sim-rules]
---

## Why
Heat is a single number with two thresholds. Lava cools by one per turn regardless of surroundings, ice freezes water probabilistically, steam condenses at a fixed 50, and charring was removed. Noita materials melt, freeze, boil, and condense against per-material points and conduct heat to neighbours, which is what makes fire, ice, and lava read as one system.

## Scope
Add neighbor heat diffusion between occupied cells, per-band ambient temperature, and a generic phase state machine driven by the catalog's melting, freezing, boiling, and condensation points. Replace the hardcoded lava-to-solid, ice-to-water, steam-to-water, and `magicLiquid` cycles with that machine, keeping their current products and rates where already tested. Use hysteresis so a cell cannot oscillate between phases each tick, and cap heat transfers and phase changes per tick.

## Acceptance
- Heat conducts from lava into adjacent rock and water at a bounded rate, and a heat source under ice melts it through the generic machine. - Steam condenses below its threshold; water freezes next to ice in a cold band; lava solidifies when cooled instead of only by its own counter. - No cell oscillates between two phases across consecutive ticks in a long-run test. - Transfer and phase-change caps are enforced and benchmarked; replays are identical; digest and rules versions are bumped and documented.
