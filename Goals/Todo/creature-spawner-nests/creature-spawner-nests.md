---
id: creature-spawner-nests
runner: claude
title: Creature spawner nests
status: todo
priority: 43
complexity: 2
epic: creatures
depends: [creature-spawner-nests-entity, creature-spawner-nests-placement, creature-spawner-nests-spawn-logic, creature-spawner-nests-destruction, creature-spawner-nests-integration, creature-spawner-nests-drawing, creature-spawner-nests-streamed]
blocked-by: []
areas: [entities]
group: creature-spawner-nests
---

## Why
Nests emit waves of creatures and respect a population cap, stopping when destroyed. Creates escalation zones players must prioritize destroying. Serves the **Hostile caves** pillar (Noita-likeness pillar 3): creatures that are physical and suffer from fire, acid, explosions, and now emerge from destructible nest structures.

## Scope
This is a parent goal that coordinates seven sub-goals. It adds no code itself; the sub-goals collectively deliver:
- `SpawnerNest` entity type with spawn timer, population cap, and destructibility
- Nest placement during world generation with validation
- Runtime spawn logic with deterministic timing from run seed
- Nest destruction handling (damage from player spells, explosions, materials)
- Full integration with `CaveRun`, snapshots, digest, and tests
- Drawing of the nests
- Nests in the streamed world, with destroyed nests saved

Non-goals: HUD markers for nests, nest-vs-nest interaction, nest AI beyond spawning.

## Acceptance
- All seven sub-goals are merged and their acceptance criteria satisfied
- Deterministic replay verified: same seed = same nest positions, same spawn sequences
- No regression in existing creature spawn tests
- `goalq.py validate` passes

## Sub-goal breakdown
| Sub-goal | Responsibility |
|---|---|
| `creature-spawner-nests-entity` | `SpawnerNest` struct, state fields, entity protocol |
| `creature-spawner-nests-placement` | World-gen placement, exclusion zones, validation |
| `creature-spawner-nests-spawn-logic` | Spawn timer, per-nest cap, RNG, roster selection |
| `creature-spawner-nests-destruction` | Damage handling, nest removal, spawn cessation |
| `creature-spawner-nests-integration` | `CaveRun` wiring, snapshot, digest, test coverage |
| `creature-spawner-nests-drawing` | Figures and states of the three nest kinds |
| `creature-spawner-nests-streamed` | Nests in the streamed world, destroyed nests saved |
