---
id: creature-infighting
title: Faction-less infighting between different species
status: todo
priority: 25
complexity: 5
track: noita
depends: [creature-pathfinding-unblock]
blocked-by: []
areas: [creature-ai, entities]
group: creature-territorial-behavior
---

## Why

Different creature species attack each other on proximity, creating emergent combat and making caves feel alive without a full faction system.

## Scope

- Creature-vs-creature proximity check in `CaveRun.advanceCreatures()`
- Different species within contact/attack range damage each other using the existing `Creature.applyDamage` pipeline
- Same species do not attack each other
- Uses existing `DamageType`, `DamageSource.contact`, and `TickResult.contact` infrastructure
- Integrated into the per-tick creature loop alongside player interactions
- Reads published snapshot; never mutates terrain

Out of scope: faction system, pack behavior, social behaviors, healing allies beyond existing `allyHealer` mode.

## Acceptance

- [ ] Two creatures of different species within contact range damage each other each tick
- [ ] Two creatures of the same species do not damage each other
- [ ] Uses existing `applyDamage` pipeline (armor, resistance, status effects)
- [ ] Deterministic: same seed + inputs = identical infighting outcomes
- [ ] `swift test --parallel -c release` passes for new tests
- [ ] Xcode macOS Debug build succeeds
