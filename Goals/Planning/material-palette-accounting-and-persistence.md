---
id: material-palette-accounting-and-persistence
title: Count each collected cell once and save the material palette
status: planning
priority: 38
complexity: 7
track: noita
depends: [character-paint-inventory]
blocked-by: []
areas: [character, sim-rules]
runner: claude
---

## Why
`collectFluid` counts one cell in both the flask and the material palette, so
collecting a liquid, pouring it back and collecting it again copies palette
cells. Save/load drops the palette but keeps the flask. Only water, oil, acid
and blood are collectible (`Sources/SimulationCore/Session/Flask.swift`), so
the 8-material cap is unreachable, and `MaterialDiscovery` gates nothing in the
palette (it only filters the app's brush picker).

## Scope
Single ownership of collected cells, palette persistence in the save format,
the list of collectible materials, and where the discovery gate applies. Out of
scope: paint input, palette HUD, sanctuary refills.

## Acceptance
- One collected cell has exactly one owner, so collect, pour, collect again
  cannot raise palette counts; a test shows this.
- The palette survives save and load exactly as the flask does (save-format
  version bump, round-trip test).
- A documented decision says which materials can be collected (including lava,
  slime, steam and magicLiquid), with tests that each can be collected or is
  refused.
- Where the `MaterialDiscovery` gate applies (simulation or HUD) is written in
  `INTERFACES.md` or `PLAN.md`.

Open before Todo: should the palette replace the flask as the single liquid
inventory instead of sitting beside it?
