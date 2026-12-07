---
id: material-reactions
title: Material reactions (water+lava=steam, oil+fire, acid+rock, etc.)
status: planning
priority: 22
track: sim-rules
depends: []
areas: [sim-rules, sim-engine]
---

## Why
17 materials exist but many only move (fall, flow, rise) without reacting with each other. Noita's "living material world" pillar requires distinct reactions: water+lava→steam, oil+fire→burning oil, acid+rock→dissolution, blood+fire→burning blood, slime+fire→toxic gas, gunpowder+fire→explosion, magic liquid+anything→transmutation. This creates emergent gameplay: player can manipulate the world by combining materials.

## Scope
- Reaction table in `MaterialBehavior` or new `MaterialReactions` module: pairs of (material A, material B) → reaction outcome(s)
- Reaction types: phase change (liquid↔gas), combustion (ignition, sustain, burnout), corrosion (acid eats rock), transmutation (magic liquid transforms), gas release
- Reactions trigger on cell adjacency (orthogonal + diagonal) during material pass or dedicated reaction pass
- Heat as catalyst: many reactions need temperature threshold (lava at 300+, fire at 200+)
- Consumption: reactants consumed, products spawned in place or adjacent
- Deterministic: same neighborhood + same RNG draw = same outcome
- Extensible: new materials add reaction rows without touching core loop
- Performance: reaction checks only on active cells (cells that moved or received heat), not full scan

## Acceptance
- Pour water on lava → steam rises (visible, hot, condenses back to water on cooling)
- Pour oil on fire → oil ignites, burns with black smoke, leaves residue
- Pour acid on rock → rock dissolves to empty over several ticks, acid consumed
- Throw magic liquid on gold → transmutes to another material (e.g., diamond)
- Gunpowder pile + fire spark → explosion (links to explosions-debris goal)
- Reactions are deterministic: seeded scenario with water+lava contact replays identically
- No reaction runs on inactive chunks (verified by dirty chunk tracking)
- Performance: reaction pass ≤ 1 ms/tick in cave_run scene (Release, M3)