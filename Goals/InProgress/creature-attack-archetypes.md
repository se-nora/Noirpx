---
id: creature-attack-archetypes
title: Ranged, charging, exploding, turret, support, and coward attacks
status: inprogress
priority: 36
track: noita
depends: [creature-species-framework, projectile-entities]
blocked-by: []
areas: [entities, spells]
---

## Why
The crawler only deals contact damage. Noita's threat variety comes from enemies that shoot, charge, explode, guard a spot, heal allies, or run away, and each telegraphs differently.

## Scope
Add attack modes to the species catalog: melee, aimed bolt, burst, charge dash, suicide blast, stationary turret, ally healer, and coward/flee. Reuse `ProjectileEntity`, explosion primitives, and the material command path for attacks. Add cooldowns, line-of-sight checks, wind-up telegraphs, and friendly fire. Ship at least five original species covering these modes.

## Acceptance
- Each attack mode has a deterministic test for wind-up, damage, cooldown, and target rules. - Projectiles are visible, simulated, and damage the player once; solid rock blocks line of sight. - Every ranged or charging attack has a visible telegraph of at least three ticks before damage. - Healers heal allies but not the player; cowards flee below a health threshold; exploders damage terrain and themselves. - Same seed and inputs replay identically.
