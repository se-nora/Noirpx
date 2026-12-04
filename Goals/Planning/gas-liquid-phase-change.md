---
id: gas-liquid-phase-change
title: Liquid-gas phase transitions (boiling, condensation, freezing, melting)
status: planning
priority: 50
track: noita
depends: [material-liquid-roster, material-gas-roster, phase-change-boil-point, phase-change-condensation, phase-change-freeze-melt]
blocked-by: []
areas: [sim-rules]
group: phase-change
---

## Why

Water↔steam exists but the roster goals (liquid-roster, gas-roster) add materials without cross-phase behavior; boiling/condensation/freezing-thaw are the highest-emergence-per-line material interactions left (pillar 1). The generic phase machine lives in material-thermal-model; this goal defines the concrete liquid→gas and gas→liquid pairs, volume expansion, and threshold-based freeze/melt for the materials those rosters add.

## Scope

In sim-rules, phase transitions keyed off the thermal model: liquid→gas at boil point with volume expansion, gas→liquid on cooling, plus one solid↔liquid pair (ice↔water). Data-driven via material-property-catalog entries when it lands; until then hardcoded pairs consistent with material-reactions style. Out of scope: new materials, reaction-graph refactor.

Split into three dispatchable sub-goals under Goals/Todo/phase-change/:
- phase-change-boil-point: liquid→gas at boil point with volume expansion
- phase-change-condensation: gas→liquid on cooling below condensation point
- phase-change-freeze-melt: solid↔liquid at freeze/melt points (ice↔water)

## Acceptance

- Fixture: water cell under lava boils to steam within T ticks (deterministic tick count asserted); steam above cold rock condenses back to water.
- Ice adjacent to heat source melts to water; water adjacent to cold freezes to ice — replay-identical digests across seeds.
- No regression in existing thermal tests (swift test filter Thermal/Reactions).
- Each sub-goal's acceptance criteria met independently; sub-goals share the sim-rules area and do not run concurrently.

## Evidence Required

New PhaseChangeTests with exact tick counts + digest; full default test tier green.
