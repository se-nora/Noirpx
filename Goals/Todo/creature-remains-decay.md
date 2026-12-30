---
id: creature-remains-decay
title: Let bodies bleed, dry, rot and burn
status: todo
priority: 10
complexity: 8
epic: creatures
depends: [creature-ragdoll-remains]
blocked-by: []
areas: [entities, sim-rules, streaming, persistence-core, rendering]
runner: claude
group: creature-bodies
---

## Why

Bodies are part of the world: they bleed while they have blood, dry, rot and burn slowly near fire. Absorbs `corpse-decay-and-cell-budget`.

## Scope

Rules, numbers and the project owner's decisions are in the parent goal `creature-bodies`; all numbers there are first values.

- `CreatureRemainsBody` gains blood left, age and char per segment, all saved. The stage is computed from them, for rules and drawing alike.
- Burning reads the fire, lava and acid cells next to each segment and writes flames, ash and bone through `enqueueRemains`.
- Corpse cells: a longer `burnoutAge` in `MaterialCatalog.swift`, and rot by a seeded sweep once a second over chunks that hold
  any, without waking sleeping chunks.
- Runs the absorbed goal's measurement: 200 kills over 20,000 ticks, with and without remains.

## Acceptance

- Decay: blood cells never exceed the supply; a creature bled out alive leaves a dry corpse; each stage comes in order; a dry body burns faster than a fresh one, and neither burns without fire nearby.
- The long-run measurement (at least 200 kills over at least 20,000 ticks, with and without remains) records remains cell count and p95 tick time in the Result, and PLAN.md's risk entry cites it.
- Showcases: a corpse going from bleeding to bone, and a body burning beside a fire; MP4 paths in the QA evidence.
- `rulesVersion` and the save format versions of both codecs are bumped, with no migration code; moved goldens are re-recorded and the reason stated.
- PLAN.md and the affected files in `docs/interfaces/` describe the new state.
