---
id: phase-change-boil-point
title: Liquid-to-gas boil point with volume expansion
status: todo
priority: 51
track: noita
depends: [material-liquid-roster, material-gas-roster, material-thermal-model]
blocked-by: []
areas: [sim-rules]
group: phase-change
---

## Why

Liquids only turn to gas when adjacent to lava or fire today. A general boil point lets any liquid vaporize when its heat crosses a material-specific threshold, which is what makes hot caves and industrial setups readable as one thermal system. New liquids from material-liquid-roster need declared boil points and gas products.

## Scope

Add a boil point per liquid material and a paired gas product. When a liquid cell's heat meets or exceeds its boil point, it converts to its paired gas with volume expansion (one liquid cell becomes N gas cells, deterministic N per material). Data-driven via the material-property-catalog when it lands; until then hardcoded pairs consistent with material-reactions style. Volume expansion respects occupancy (gas only expands into empty or displaceable cells). Capped per tick to prevent runaway. Replay-identical digests; seeded RNG only.

Out of scope: new materials (those come from material-liquid-roster / material-gas-roster), reaction-graph refactor.

## Acceptance

- Water at heat ≥ boil point converts to steam within an asserted deterministic tick count; steam above cold rock condenses back to water (covered by phase-change-condensation).
- Volume expansion: boiling one water cell yields exactly N steam cells (N declared per material), filling adjacent empty cells in a fixed order.
- Every liquid from material-liquid-roster declares a boil point, gas product, and expansion count; each has a reaction test.
- No cell oscillates between liquid and gas across consecutive ticks (hysteresis).
- Deterministic replay passes; identical seeds produce identical digests.
- Full default test tier green; no test over 3 s.

## Evidence Required

New BoilPointTests with exact tick counts + digest; expansion count assertions per liquid.
