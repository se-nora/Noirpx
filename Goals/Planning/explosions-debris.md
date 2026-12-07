---
id: explosions-debris
title: Explosions and flying debris/particles
status: planning
priority: 24
track: sim-rules
depends: [projectile-entities, material-reactions]
areas: [sim-rules, sim-engine, rendering, spell-system]
---

## Why
No explosions or flying debris exist. Noita's living material world has explosions that destroy terrain, knock back creatures/player, and spawn debris particles (rock chunks, gold nuggets, burning embers). Spellcraft needs explosive spells (fireball, bomb, nuke). This goal delivers the visceral "everything destructible" promise.

## Scope
- `Explosion` command in simulation: center, radius, force, damage, fire chance, debris spawn table
- Explosion resolves in dedicated pass after material pass: damage to creatures/player in radius, terrain destruction (cells → empty), debris spawn, fire ignition on flammable materials
- Debris: `DebrisParticle` entities with position, velocity, angular velocity, material type, lifetime, gravity; simulate as lightweight rigid bodies (AABB collision with world)
- Debris types: rock chunks (from destroyed rock), gold nuggets (from destroyed gold), burning embers (from burning materials), ice shards, slime globs
- Debris can be collected (gold) or cause damage (sharp rock, burning ember)
- Projectile impact can trigger explosion (explosive projectile + material-reactions)
- Wand modifier `explosion_radius`, `explosion_damage` scales explosion
- Explosion flash: `BlastFlash` event (already exists) for renderer + audio
- Deterministic: same explosion parameters + RNG = same debris positions/velocities

## Acceptance
- Cast fireball spell → explosion at impact, 5-cell radius terrain destroyed, 10-20 debris particles fly outward, nearby creatures/player take damage and knockback
- Shoot explosive projectile at oil pool → explosion ignites oil, chain reaction
- Gold debris can be collected by walking over it (adds to gold counter)
- Debris settles and becomes static material cells after lifetime expires (rock chunks → rock cells)
- Replay test: explosion scenario with 50 debris particles replays to identical digest
- Performance: explosion with 50 debris adds ≤ 2 ms/tick for 3 ticks (Release, M3)
- Visual: debris rendered with per-material colors, rotation visible