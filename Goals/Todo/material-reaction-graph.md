---
id: material-reaction-graph
title: Tag-based reactions instead of hardcoded pairs
status: todo
priority: 52
complexity: 8
runner: claude
epic: materials
depends: [material-property-catalog, material-terrain-tiers, material-liquid-roster]
blocked-by: []
areas: [sim-rules]
---

## Why
The roughly ten reactions live inside individual behaviors, so only the exact pairs someone coded react. Noita reacts by tags such as corrodible, soluble, burnable, freezable, and meltable, which makes new materials react immediately. Without a graph, the roster goals above would each need more bespoke code.

## Scope
Add a declarative reaction table keyed by material or tag pair with probability, heat delta, products, and per-tick caps. Migrate every existing reaction unchanged, then add tag rules: acid corrodes corrodible materials by hardness, water dissolves soluble ones, fire chars burnable ones, cold freezes freezable ones, and hot metal oxidizes or rusts where configured. Draw randomness from the seeded stream in a fixed order independent of cell iteration order.

The table also covers pressure reactions (gunpowder with fire or pressure explodes) and publishes a reaction event that audio, particles and light can consume.

## Acceptance
- Every existing reaction is represented in the table and still passes its test. - Tag rules apply to all members without per-material code; a new material with a tag reacts with no code change. - Conservation, single-application, and ordering tests pass; no reaction consumes the same cell twice in one tick. - Replay is deterministic and `docs/interfaces/materials-reactions.md` documents the table and cap rules.
- Gunpowder with fire explodes.
- Each applied reaction publishes one reaction event.
- Phased-schedule digests are identical for 1, 4, 16 and 64 workers.
- A `MaterialReactions` showcase scenario shows the core reactions.
