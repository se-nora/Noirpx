---
id: material-teleport-polymorph
title: Teleport and polymorph liquids
status: todo
priority: 57
complexity: 8
runner: claude
epic: materials
depends: [material-stains-and-coatings, material-liquid-roster]
blocked-by: []
areas: [sim-rules, player]
---

## Why
Noita turns two liquids into movement and transformation mechanics: teleportatium relocates, polymorphine changes what the player is. Noirpx has no material-driven movement or transformation, so its liquids are only hazards and fuel.

## Scope
Add a stable and an unstable teleport liquid that relocate the player or a creature to a deterministic nearby valid cell with a cooldown and fall-safety check, and a polymorph liquid that temporarily transforms the player into an original critter with different collision and movement, no inventory, and a timed or damage-triggered revert. Include creature equivalents and cap relocations per tick.

## Acceptance
- Teleport destinations are supported, non-hazard cells; the unstable variant varies deterministically from the seed. - Polymorph changes collision and movement, hides the inventory, and reverts on timer or damage without losing run state. - No teleport or polymorph sequence can soft-lock the run or place an entity inside rock. - Replay passes; screenshots show both effects.
