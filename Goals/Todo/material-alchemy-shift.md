---
id: material-alchemy-shift
title: Mixing recipes and a limited fungal shift
status: todo
priority: 55
complexity: 8
runner: claude
epic: materials
depends: [material-reaction-graph, material-liquid-roster]
blocked-by: []
areas: [sim-rules, worldgen]
---

## Why
Noita's alchemy and Fungal Shift rewrite the material palette mid-run, making the world itself a puzzle. Noirpx's 15 materials are fixed for every seed, so exploration cannot change what the world is made of.

## Scope
Add flask and pool mixing recipes that consume two or three declared ingredients and produce one new material, plus one fungal shift per run that converts one material type to another across loaded cells. Recipes appear in the HUD once discovered. Choose the shift deterministically from the run seed and cap converted cells per tick and per run.

## Acceptance
- A recipe table with tests produces each output exactly once from its ingredients and consumes them. - A shift converts existing cells deterministically, updates biome and spawn references, and cannot chain into an unbounded conversion. - The HUD lists discovered recipes and the current shift. - Replay matches for the same seed and inputs; conversion caps are tested.
