---
id: spell-system
title: Spell system
status: planning
priority: 46
track: noita
depends: [character-controller, health-damage-system, material-property-catalog]
blocked-by: []
areas: [sim-rules, spells]
group: ""
---

## Why

PLAN.md pillar 1 lists "spell system (stub only)" as missing. The current code has `SpellProjectileState` and `CraftingSession` excluded from saves (reset on load) but no actual spell casting, projectile simulation, wand mechanics, or spell mixing. Spells are core to Noita-like play: wands, spells, modifiers, projectile physics, recoil, and the crafting/mixing minigame.

## Scope

- Wand component: slots, cast delay, recharge time, spread, mana, capacity
- Spell data: projectile type, damage, speed, lifetime, trails, modifiers, triggers
- Projectile simulation: position, velocity, gravity, homing, bounce, pierce, friendly fire
- Cast system: input -> wand evaluation -> projectile spawn with RNG (SplitMix64 per wand)
- Recoil: impulse applied to character on cast
- Spell mixing: crafting session combines materials into new spells (per-run, not saved)
- Projectile vs material grid: collision, destruction, explosion, status application
- Projectile vs creatures: damage, status, knockback

Out of scope: wand UI, spell book UI, specific spell roster (data-driven later), audio/visuals.

## Acceptance

- Character can equip a wand, cast spells on input, projectiles simulate deterministically
- Projectiles collide with materials and creatures, apply damage/status/explosions
- Recoil moves character; same seed + inputs = bit-identical projectile paths
- Crafting session combines materials into spells per run (resets on load)
- Wand stats (cast delay, spread, mana) affect casting behavior
- No presentation-layer mutation of simulation state