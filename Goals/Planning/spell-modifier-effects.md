---
id: spell-modifier-effects
title: Implement spell modifier effects in WandController
status: planning
priority: 10
track: noita
depends: []
blocked-by: []
areas: [spell-system]
---

## Why

Spellcraft pillar is ⚠️ — wands, spells, mana, and the crafting grid exist, but `WandController.applyModifier` has STUBS for every modifier. The modifiers (double_cast, speed_up, heavy_shot, trigger, timer, death, multicast, divide_by, damage_plus) are the core of Noita's spell depth. This is the single highest-impact gap: infrastructure is ready, zero new architecture needed, immediate player-visible payoff.

## Scope

- Fill STUBS in `WandController.applyModifier` for each modifier:
  - `double_cast`: next non-modifier spell casts twice
  - `speed_up`: increases projectile speed, reduces lifetime
  - `heavy_shot`: increases damage, reduces speed, increases recoil
  - `trigger`: payload spell fires on collision/expiry
  - `timer`: payload spell fires after N ticks
  - `death`: payload spell fires on projectile death
  - `multicast`: fires multiple spells simultaneously
  - `divide_by`: splits projectile into N copies with spread
  - `damage_plus`: adds flat damage to next projectile
- Add deterministic RNG per modifier chain (reuse SplitMix64 from wand)
- Add unit tests per modifier verifying observable simulation change
- Reuses existing `WandController`, `ProjectileBlueprint`, `Spell`, `RecipeRegistry`

Out of scope: wand UI, spell book UI, specific spell roster (data-driven later), visual/audio feedback.

## Acceptance

- [ ] Each modifier changes projectile behavior observably in simulation tick
- [ ] Deterministic replay verified with fixed seed (same wand + inputs = bit-identical)
- [ ] Existing `WandControllerTests` pass; new modifier tests added
- [ ] `swift test --parallel -c release` passes
- [ ] No presentation-layer mutation of simulation state