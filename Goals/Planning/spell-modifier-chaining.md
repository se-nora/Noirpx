---
id: spell-modifier-chaining
title: Spell modifier chaining
status: planning
priority: 35
track: noita
depends: [spell-system]
blocked-by: []
areas: [spells, sim-rules]
---

## Why
`Spell.isModifier` exists but no chaining logic runs. Modifier chaining (Damage Plus → Trigger → Spark Bolt) is the core emergent gameplay loop of Noita-like wand editing. Sanctuary shop already gates wand editing; this unlocks its payoff.

## Scope
- `CastState` stack for modifier evaluation order
- Recursive trigger resolution (`Trigger`, `Timer`, `Death`)
- `DrawMany` / `DivideBy` / `Multicast` semantics
- Deterministic RNG per modifier chain (SplitMix64 per wand)
- Reuses `WandController`, `Spell`, `RecipeRegistry`

## Acceptance
- [ ] Wand with `Spark Bolt` + `Damage Plus` + `Speed Up` shows combined projectile stats
- [ ] `Trigger` spell casts payload on expiry/collision deterministically
- [ ] Same seed + wand + inputs = bit-identical modifier resolution
- [ ] No presentation-layer mutation of simulation state