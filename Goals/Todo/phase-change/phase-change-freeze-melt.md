---
id: phase-change-freeze-melt
title: Solid-to-liquid freeze and melt thresholds
status: todo
priority: 53
track: noita
depends: [material-liquid-roster, material-gas-roster, material-thermal-model]
blocked-by: []
areas: [sim-rules]
group: phase-change
---

## Why

Ice↔water exists but freezing is probabilistic (heat==0, direction==1, (x&7)==0) and melting is adjacency-based. A temperature-threshold freeze/melt makes the pair deterministic and consistent with boil/condense: water freezes to ice at/below its freeze point, ice melts to water at/above its melt point. Extends to other liquid-solid pairs from the rosters.

## Scope

Add a freeze point and melt point per material. Water below its freeze point becomes ice; ice above its melt point becomes water. Threshold-based, not probabilistic or adjacency-based. Hysteresis prevents oscillation between solid and liquid across consecutive ticks. Capped per tick. Replay-identical digests; seeded RNG only. Existing ice↔water behavior is replaced by the threshold machine, keeping current products and rates where already tested.

Out of scope: new materials (from material-liquid-roster), reaction-graph refactor, new solid materials beyond ice.

## Acceptance

- Water at/below freeze point becomes ice within an asserted deterministic tick count; ice at/above melt point becomes water.
- No cell oscillates between ice and water across consecutive ticks (hysteresis).
- Ice adjacent to heat source melts to water; water adjacent to cold freezes to ice — replay-identical digests across seeds.
- Every liquid from material-liquid-roster that has a solid form declares freeze and melt points; each has a reaction test.
- Deterministic replay passes; identical seeds produce identical digests.
- Full default test tier green; no test over 3 s.

## Evidence Required

New FreezeMeltTests with exact tick counts + digest; per-pair freeze/melt point assertions.
