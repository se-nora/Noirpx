---
id: creature-material-trails
title: Elemental auras and terrain-changing creatures
status: inprogress
priority: 38
complexity: 6
track: noita
depends: [creature-species-framework, creature-defenses-and-status, material-reactions]
blocked-by: []
areas: [sim-rules]
runner: claude
---

## Why
Noita creatures change the world around them: firebugs ignite oil, acid slimes leave acid, frost creatures freeze water, and burrowers leave rubble. That coupling is a large part of the material-simulation fantasy.

## Scope
Give species optional emission and consumption profiles: fire aura ignites flammables, acid trail writes acid, frost aura freezes water, slime trail writes slime, burrower leaves rubble, and some creatures drink or burn liquids. Route all writes through the ordinary command path, cap cells per tick and per level, and keep the reaction deterministic.

## Acceptance
- A fire creature ignites an oil pool; an acid creature leaves a damaging trail; a frost creature freezes a shallow pool; a burrower leaves rubble. - Per-tick and per-run write caps are enforced and tested. - Terrain writes are deterministic for the same seed and do not consume the simulation RNG at different rates. - At least two species have material interactions that damage or block the player.
