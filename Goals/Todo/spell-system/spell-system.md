---
id: spell-system
title: Spell system
status: todo
priority: 46
complexity: 3
track: noita
depends: [character-controller, health-damage-system, material-property-catalog, spell-modifier-effects, spell-modifier-chaining, wand-casting-core, projectile-physics, recoil-application, projectile-material-interaction, projectile-creature-interaction]
blocked-by: []
areas: [sim-rules, spells]
group: spell-system
---

## Why

PLAN.md pillar 2 (Spellcraft) makes spells a core pillar: wands, spells, mana, cooldown, projectile physics, recoil, and deterministic replay. The code already has wand stats (wand-stats, 0.47.0), projectile entities (projectile-entities, 0.40.0), and modifier infrastructure, but casting is a stub, recoil exists on ProjectileBlueprint yet is never applied to the character, and bounce/friendly-fire are not implemented. Spell mixing/crafting is out of scope (handled elsewhere / removed). This umbrella goal organizes the independently deliverable sub-goals that turn spells into a playable Noita-like system.

## Scope

Orchestrates five independently deliverable sub-goals in dependency order. No code changes live in this parent goal; delivery is the merge of the sub-goals.

- **wand-casting-core** — wand evaluation: cast input → projectile spawn with per-wand SplitMix64 RNG; wand stats (cast delay, recharge, spread, mana, capacity) govern casting.
- **projectile-physics** — projectile simulation: position, velocity, gravity, homing, bounce, pierce; adds `bounce` and `friendlyFire` flags to `ProjectileBlueprint.Flags`.
- **recoil-application** — applies `ProjectileBlueprint.recoil` as an impulse to the character on cast (M4 priority).
- **projectile-material-interaction** — projectile collision with the material grid: destruction, explosions, footprint placement.
- **projectile-creature-interaction** — hit → damage → die (core M4 required); status/knockback deferred to a follow-up after `creatures` and `health-damage-system`.

Out of scope: spell mixing/crafting (removed from this goal), wand UI, spell book UI, specific spell roster (data-driven later), creature status/knockback (stretch), audio/visuals.

## Acceptance

- [ ] `wand-casting-core` merged
- [ ] `projectile-physics` merged (bounce + friendlyFire flags; deterministic paths)
- [ ] `recoil-application` merged (recoil moves character on cast)
- [ ] `projectile-material-interaction` merged (material collision, footprint, explosions)
- [ ] `projectile-creature-interaction` merged (hit → damage → die)
- [ ] Deterministic replay: same seed + inputs = bit-identical projectile behavior
- [ ] No presentation-layer mutation of simulation state
- [ ] `swift test --parallel -c release` passes on final integration