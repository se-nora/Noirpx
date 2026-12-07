---
id: projectile-entities
title: Physical projectile entities for spells
status: planning
priority: 20
track: gameplay
depends: []
areas: [spell-system, sim-rules, sim-engine]
---

## Why
Spells are currently instant ray-cast (hit-scan). Noita's spellcraft pillar requires physical projectiles with velocity, lifetime, gravity, collision, and material interaction. This is the foundation for wand modifiers (homing, bounce, gravity, lifetime), creature combat, and emergent spell builds. Without projectile entities, wand stats/modifiers and creature interactions cannot exist.

## Scope
- New `ProjectileEntity` type in SimulationCore with position, velocity, lifetime, damage, material interaction flags
- Projectile spawn from wand cast (replacing ray-cast for projectile spells)
- Per-tick projectile advancement in `Simulation.advanceProjectiles` (after material pass, before creature pass)
- Collision with world (materials), creatures, and player
- Material interaction: projectiles can ignite, freeze, corrode, or transform materials on impact
- Gravity and drag per projectile type
- Deterministic RNG for spread/jitter (per-wand SplitMix64 already exists via spell-modifier-multicast)
- Projectile snapshot in `SimulationSnapshot` for rendering and replay
- Recipes updated: projectile spells (spark bolt, fireball, etc.) spawn entities; utility spells (heal, teleport) stay instant

## Acceptance
- Cast a spark bolt → visible projectile travels, arcs with gravity, hits wall/creature, deals damage, expires on lifetime
- Projectile collisions are deterministic: same seed + inputs = same hit positions
- Projectile-material interactions: fire projectile ignites oil/pitch; ice projectile freezes water; acid projectile corrodes rock
- Wand modifier `speed_up` increases projectile velocity; `heavy_shot` reduces velocity but increases damage
- Replay test: 100-tick scenario with projectile casts replays to identical digest
- Performance: projectile pass adds ≤ 0.5 ms/tick at 200 active projectiles (Release, M3)