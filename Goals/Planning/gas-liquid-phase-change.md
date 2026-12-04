---
id: gas-liquid-phase-change
title: Liquid-gas phase transitions (boiling, condensation, freezing, melting)
status: planning
priority: 50
track: noita
depends: [material-liquid-roster, material-gas-roster]
blocked-by: []
areas: [sim-rules]
---

## Why

Water↔steam exists but the roster goals (liquid-roster, gas-roster) add materials without cross-phase behavior; boiling/condensation/freezing-thaw are the highest-emergence-per-line material interactions left (pillar 1).

## Scope

In sim-rules, phase transitions keyed off the thermal model: liquid→gas at boil point with volume expansion, gas→liquid on cooling, plus one solid↔liquid pair (ice↔water). Data-driven via material-property-catalog entries when it lands; until then hardcoded pairs consistent with material-reactions style. Out of scope: new materials, reaction-graph refactor.

## Acceptance

- Fixture: water cell under lava boils to steam within T ticks (deterministic tick count asserted); steam above cold rock condenses back to water.
- Ice adjacent to heat source melts to water; water adjacent to cold freezes to ice — replay-identical digests across seeds.
- No regression in existing thermal tests (swift test filter Thermal/Reactions).

## Evidence Required

New PhaseChangeTests with exact tick counts + digest; full default test tier green.