---
id: creature-pack-placement-coords
title: Creature packs placed at negative world coordinates
status: inprogress
priority: 43
track: noita
depends: []
blocked-by: []
areas: [entities, world-gen]
complexity: 4
---

## Why
`tryPlacePack` in `Sources/SimulationCore/Session/CreatureSpawn.swift` compares centred world coordinates with grid bounds (`mx >= 1`, `my >= 1`), so pack members appear to be placed only at positive world x and y. Found by reading the code; not reproduced by a run.

## Scope
- Check pack member positions against the world-coordinate bounds of the layout.
- Out of scope: pack size, weights and roster changes.

## Acceptance
- A regression test that fails on main shows a pack forming at negative world coordinates.
- Every golden digest or scenario fingerprint that moves is recorded again, with the reason.

## Result
