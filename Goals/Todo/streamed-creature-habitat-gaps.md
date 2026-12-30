---
id: streamed-creature-habitat-gaps
title: Fill streamed creature slots whose rolled kind has no site
status: todo
priority: 40
complexity: 4
epic: creatures
depends: [streamed-creature-spawn-plan, cave-run-creature-habitat-gaps]
blocked-by: []
areas: [entities, creature-ai, worldgen, streaming]
runner: claude
refinement-costs: 1.69
refinement-costs-architect: 0.57
refinement-costs-manager: 0.97
refinement-costs-po: 0.15
---

## Why
The streamed spawn plan leaves a slot empty when generated terrain has no site for the rolled kind, so parts of the world are thinner than the roster intends: measured density against target runs from 57% (band 1) and 67% (band 6) to 84%. Band 1 loses most to lava-bound kinds (crawler placed 0 of 77 rolls, emberwing 1 of 42). Serves PLAN.md pillar 3 (Hostile caves).

## Scope
- When the rolled kind has no site, re-roll once in the same band, excluding that kind and drawing from the same slot stream; if that fails too, the slot stays empty (`StreamedCreatureSpawn.swift`).
- Terrain is unchanged and no streamed-only spawn rules are added.
- A re-roll cannot help a kind with no site anywhere. slimeskimmer depends on the rule change in `cave-run-creature-habitat-gaps`; if it still places in no band, the pass ends blocked and asks the project owner. It adds no terrain and changes no roster row.
- Files: `StreamedCreatureSpawn.swift`, its tests, the "Creatures" section of `docs/interfaces/world-streaming.md`, one showcase scenario.
- Non-goals: Cave Run planning, packs, the live creature cap, terrain, unlimited re-rolls.

## Acceptance
- In `testSweepHoldsEveryRuleInEveryBandAndPrintsDensity` (4,096 chunks per band), every band reaches at least 0.70 of its target as the roster stands after `cave-run-creature-habitat-gaps`. If 0.70 proves unreachable, state the measured value and pin a floor no lower than 0.60.
- `neverPlaced` is empty: every rostered kind spawns in at least one of its bands.
- A test shows that a slot whose first kind has a site keeps its kind; a changed site is allowed only where an earlier slot was newly filled.
- A test shows at most one re-roll per slot.
- Plans are identical in any query order, and the safe-distance and run-start tests pass.
- Local Mac plan cost per chunk is reported before and after.
- Moved pins are listed, and a showcase shows the fuller streamed area.
