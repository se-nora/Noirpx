---
id: spell-modifier-chaining
title: Spell modifier chaining
status: planning
priority: 35
track: noita
depends: [spell-modifier-trigger-payloads, spell-modifier-draw-divide]
blocked-by: []
areas: [spells, sim-rules]
group: spell-modifiers
---

## Why

`Spell.isModifier` exists but full chaining logic is incomplete. Modifier chaining (Damage Plus → Trigger → Spark Bolt) is the core emergent gameplay loop of Noita-like wand editing. The stat modifier foundation (core-effects) and multicast are already landed. The missing pieces are payload spells (Trigger/Timer/Death) and slot-sequence modifiers (DrawMany/DivideBy).

## Scope

Parent goal organizing two sub-goals:
- `spell-modifier-trigger-payloads`: Trigger/Timer/Death spells that carry a payload blueprint and resolve it on impact/timer/death.
- `spell-modifier-draw-divide`: DrawMany/DivideBy modifiers that manipulate wand slot sequences.

Depends on `spell-system` conceptually; the spell-system code (WandController, Spell, Wand, RecipeRegistry) is already implemented even though the spell-system goal file is still Planning. Not a hard block.

Out of scope: wand UI, sanctuary integration, character recoil application, true multi-slot multicast beyond N=3.

## Acceptance

- [ ] Both sub-goals merged and `swift test` passes
- [ ] Deterministic replay: same seed + wand + inputs = bit-identical modifier resolution
- [ ] No presentation-layer mutation of simulation state