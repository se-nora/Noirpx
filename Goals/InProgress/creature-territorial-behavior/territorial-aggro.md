---
id: territorial-aggro
title: Aggro radius chase when player enters territory
status: inprogress
priority: 25
complexity: 4
track: noita
depends: [territory-component]
blocked-by: []
areas: [creature-ai, entities]
runner: claude
group: creature-territorial-behavior
---

## Why

Creatures defend their territory by chasing the player when they enter it, creating emergent defense behavior without a faction system.

## Scope

- Aggro radius: creature chases player when player is inside creature's territory radius
- Uses existing `detectionRadius` / `loseInterestRadius` from `CreatureSpecies` for the chase distance
- When player leaves territory, creature returns to patrol (or idle/wander)
- Integrated into `Creature.advance()` state machine via `updateState`
- Reads published snapshot; never mutates terrain

Out of scope: infighting between creatures (see creature-factions-and-packs), full faction system.

## Acceptance

- [ ] Creature chases player when player enters its territory radius
- [ ] Creature returns to patrol/idle when player leaves territory
- [ ] No chase outside territory (uses existing detection radius as fallback)
- [ ] Deterministic: same seed + inputs = identical aggro behavior
- [ ] `swift test --parallel -c release` passes for new tests
- [ ] Xcode macOS Debug build succeeds
