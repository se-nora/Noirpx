---
id: material-stains-and-coatings
title: Liquids coat entities and wash off
status: todo
priority: 53
complexity: 7
epic: materials
depends: [material-liquid-roster, creature-defenses-and-status]
blocked-by: []
areas: [sim-rules, player]
runner: claude
---

## Why
Liquids only damage on body overlap. In Noita a liquid coats the player and enemies, confers a status (burning, toxic, slippery, wet), transfers on contact, and washes off in water. That coupling is why flasks, oil, and water matter beyond pouring.

## Scope
Add a stain layer to the player and creatures storing per-material amounts with deterministic decay. Apply stains on liquid overlap and flask throws, map them to the existing creature/player status effects, wash them in water, and transfer them on melee contact. A blood, oil or slime droplet that hits the player or a creature (blood-droplets-stain, if merged) applies the same stain as liquid overlap. Show active stains on the HUD. Keep creature-specific resistance rules in `creature-defenses-and-status` and consume them here.

## Acceptance
- Oil-coated player ignites from a spark; water washes all stains; toxic stain ticks damage until removed. - Stains transfer from a coated creature to the player on contact and decay deterministically. - The HUD lists active stains and remaining duration. - Replay passes; whether stains enter the save or snapshot digest is documented and tested.
