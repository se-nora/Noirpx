---
id: biome-hazard-scan-coords
title: Biome hazard scan reads the right cells
status: todo
priority: 43
track: noita
depends: [boss-arena-daily-seeds]
blocked-by: []
areas: [worldgen, sim-rules]
complexity: 4
runner: claude
---

## Why
`spawnBiomeHazards` passes grid coordinates to a `materialAt` that takes world coordinates, so the Frozen Vault falling ice appears to be checked against the wrong cells. Its vertical direction also appears inverted: it asks for empty cells at higher y and spawns above the ice, while `BiomeHazard` falls toward lower y. Found by reading the code; not reproduced by a run.

## Scope
- Convert grid coordinates to world coordinates in the hazard scan.
- Look for the empty cells below the ice and spawn the hazard there.
- Out of scope: new hazards, hazard damage and counts.

## Acceptance
- A regression test that fails on main uses an authored grid with ice over two empty cells and gets a hazard there. On the Frozen Vault level of the five daily seeds (`DailyWorld.seeds`) every spawned hazard is under ice with two empty cells below.
- Every golden digest or scenario fingerprint that moves is recorded again, with the reason.

## Result
