---
id: material-core-reactions
title: Core material cross-reactions (water+lava=steam, fire+oil=explosion, acid+rock)
status: planning
priority: 17
track: noita
depends: [material-property-catalog, material-thermal-model]
blocked-by: []
areas: [sim-rules, sim-engine]
---

## Why

PLAN.md pillar 1 (living material world) lists "Reactions between materials (`material-reactions`)" as missing. The `material-reaction-graph` goal (p52, waiting) depends on `material-property-catalog`, `material-terrain-tiers`, `material-liquid-roster` and aims for a full reaction graph. This goal implements the foundational, high-impact cross-reactions that define Noita-like emergent gameplay: water + lava → steam + rock, fire + oil/pitch → explosion + fire spread, acid + rock/sand → empty + gas. These unblock explosion mechanics, steam dynamics, and acid terrain destruction.

## Scope

**Core (SimulationCore/Materials):**
- `MaterialReaction` struct: `trigger: MaterialPair`, `consumes: Bool`, `products: [Material: Probability]`, `thermalDelta: Int32`, `emitsExplosion: Bool`, `emitsDebris: Bool`
- `MaterialReactionRegistry` — static registry of core reactions:
  - `Water + Lava` → `Steam (0.7) + Rock (0.3)`, `thermalDelta: -2000`, `emitsDebris: true`
  - `Fire + Oil` → `Fire (1.0) + Explosion (power 15)`, `thermalDelta: +500`, `emitsExplosion: true`
  - `Fire + Pitch` → `Fire (1.0) + Explosion (power 10)`, `thermalDelta: +300`, `emitsExplosion: true`
  - `Acid + Rock` → `Empty (0.8) + Gas (0.2)`, `thermalDelta: 0`, `emitsDebris: true`
  - `Acid + Sand` → `Empty (1.0)`, `thermalDelta: 0`
  - `Water + Fire` → `Steam (1.0)`, `thermalDelta: -500`
  - `MagicLiquid + any` → polymorphic (transmutes target, deferred)
- `Simulation.resolveReactions(at: CellPosition, neighbors: [CellPosition: Material]) -> [ReactionEvent]` — called after material movement, before thermal
- `ReactionEvent` — `position`, `reaction`, `products`, `explosionPower?`, `debrisMaterial?` for `particle-debris-system` and `explosion-mechanics`

**Integration:**
- Called in `Simulation.advance` after material movement phase, before thermal phase
- Products placed via simulation commands (respecting command budget)
- Explosion power queues into `sim-explosion-queue-ring`
- Debris material queues into `particle-debris-system`

**Tests:**
- Unit tests: each core reaction produces expected products, thermal delta, explosion/debris flags
- Determinism test: same neighborhood + RNG → identical reaction outcomes
- Sandbox scenarios: `WaterMeetsLava`, `FireOilExplosion`, `AcidDissolvesRock` — each runs 200 ticks, verifies products, renders to MP4

## Acceptance

- Water cell falling into lava pool produces steam column and rock crust; steam rises, rock accumulates
- Fire landing on oil pool triggers explosion (power 15), spreads fire, spawns debris
- Acid poured on rock wall dissolves it over ~10 seconds, creating empty space
- All reactions deterministic for same seed, world state, RNG
- Sandbox scenarios render to MP4 showing each reaction
- `swift test --parallel -c release` passes; no regression to existing material tests

## Result

Written at delivery.