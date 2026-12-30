---
id: creature-individuals
title: Make no two spawned creatures alike
status: todo
priority: 10
complexity: 7
epic: creatures
depends: [creature-figures, creature-health-thousandths]
blocked-by: []
areas: [entities, sim-rules, worldgen, streaming, persistence-core, rendering]
runner: claude
group: creature-bodies
---

## Why

Ten creatures of a kind are identical. The project owner wants visible differences that matter in play, without exaggeration.

## Scope

Rules, numbers and the project owner's decisions are in the parent goal `creature-bodies`; all numbers there are first values.

- `Creature` stores one small trait seed, hashed from run seed and creature id, never drawn from the simulation's random
  numbers. New `CreatureTraits` computes the percentages from it; only the seed is saved and put in digests.
- `width`, `height`, `maxHealth`, `moveInterval`, damage and blood in `Creature.swift` read through the traits instead of straight from
  `species(for:)`. Fractional speeds need a finer movement counter, which `creature-joint-severing` reuses for limping.
- Placement (`CreatureSpawn.swift`, `StreamedCreatureSpawn.swift`, `NestPlacement.swift`, splits and summons in
  `CreatureTick.swift`) checks room for the kind's largest box, so every individual fits.
- Health and armour are counted in thousandths since `creature-health-thousandths`; traits scale them in that unit.

## Acceptance

- Individuals: ten crawlers from one seed differ in size, legs, health and strength, stay within the ranges, and come out identical when replayed or loaded; averages over 1,000 match the kind; every individual fits where it spawns.
- Showcase: ten crawlers side by side, then moving; MP4 path in the QA evidence.
- `rulesVersion` and the save format versions of both codecs are bumped, with no migration code; moved goldens are re-recorded and the reason stated.
- PLAN.md and the affected files in `docs/interfaces/` describe the new state.
