---
id: material-electricity
title: Conduction through liquids and metals
status: todo
priority: 56
complexity: 8
runner: claude
epic: materials
depends: [material-property-catalog, material-liquid-roster, creature-defenses-and-status]
blocked-by: []
areas: [sim-rules]
---

## Why
Metal and water are inert. Noita electricity travels through water and conductive metal, shocks the player and creatures, and ignites flammables, which makes wet floors and metal veins tactical.

## Scope
Add a per-cell charge state for catalog-conductive materials and liquids, spark propagation with distance falloff, a per-tick cell cap, shock damage and the electrified status for the player and creatures, ignition of flammables along the path, and a short-lived visual arc that follows the charged cells. A spark has a seeded chance to ignite each flammable cell it touches. Insulators stop the spread.

## Acceptance
- A spark travels along a water stream and a metal vein and stops at rock or an insulator. - Shock stuns or damages the player and creatures; wet targets take more. - Propagation respects the per-tick cap and benchmark; no unbounded spread. - Replay is deterministic; the arc renders without changing the digest.
