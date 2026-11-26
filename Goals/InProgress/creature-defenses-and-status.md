---
id: creature-defenses-and-status
title: Damage types, resistances, armor, and status effects
status: inprogress
priority: 37
track: noita
depends: [creature-species-framework, material-reactions]
blocked-by: []
areas: [sim-rules]
---

## Why
Every Noirpx creature takes the same damage from every source. Noita creatures are fleshy, armored, mechanical, or elemental, and burn, freeze, get poisoned, or conduct electricity differently.

## Scope
Add damage types (physical, fire, acid, electric, frost, explosive, poison) and a per-species resistance/immunity/weakness profile plus optional armor or shield points. Add creature status effects: burning, wet, frozen, poisoned, electrified, stunned, and berserk, with durations, sources, interactions (water quenches, frost freezes wet, electricity conducts through wet), and deterministic ticks. Keep player status effects out of this goal.

## Acceptance
- A resistance matrix test covers every damage type against fleshy, armored, mechanical, and elemental profiles. - Fire-immune creatures survive lava; mechanical creatures ignore poison but are weak to electric; armored creatures reduce physical damage until armor breaks. - Wet plus electric stuns; water removes burning; frozen creatures cannot move or attack until thawed. - Status tick order and durations replay identically; snapshot digest rules are documented and tested.
