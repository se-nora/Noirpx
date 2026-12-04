---
id: phase-change-condensation
title: Gas-to-liquid condensation on cooling
status: todo
priority: 52
track: noita
depends: [material-liquid-roster, material-gas-roster, material-thermal-model]
blocked-by: []
areas: [sim-rules]
group: phase-change
---

## Why

Steam condenses to water at a hardcoded heat of 50, but no other gas condenses. As material-gas-roster adds smoke, toxic gas, flammable gas, spores, and vapours, each needs a condensation point and a paired liquid product so gases can return to liquid form when cooled — completing the phase cycle and making cold rock, water, and ice meaningful heat sinks.

## Scope

Add a condensation point per gas material and a paired liquid product. When a gas cell's heat drops at or below its condensation point, it converts to its paired liquid at its current position. Generalizes steam's existing fixed-50 condensation to all gases. Data-driven via the material-property-catalog when it lands; until then hardcoded pairs consistent with material-reactions style. Condensation takes precedence over movement; a condensing gas cell becomes liquid at its current position. Capped per tick; hysteresis prevents gas↔liquid oscillation.

Out of scope: new materials (from material-gas-roster / material-liquid-roster), reaction-graph refactor.

## Acceptance

- Steam below its condensation point becomes water at its current position (existing behavior, now covered by this goal's tests).
- Every gas from material-gas-roster declares a condensation point and liquid product; each has a reaction test.
- Gases dissolve or condense in water and have finite lifetimes (lifetime from material-gas-roster).
- No cell oscillates between gas and liquid across consecutive ticks (hysteresis).
- Deterministic replay passes; identical seeds produce identical digests.
- Full default test tier green; no test over 3 s.

## Evidence Required

New CondensationTests with exact tick counts + digest; per-gas condensation point assertions.
