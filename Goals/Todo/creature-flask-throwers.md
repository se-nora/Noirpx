---
id: creature-flask-throwers
title: A hostile creature throws a material flask at the player
status: todo
priority: 50
complexity: 8
epic: creatures
depends: []
blocked-by: []
areas: [entities, sim-rules, persistence-core, worldgen]
runner: claude
refinement-costs: 0.39
refinement-costs-general-purpose: 0.36
refinement-costs-manager: 0.03
---

## Why
The only flask carrier is the `healmender`, an ally healer that flees. No hostile creature uses
a flask, so spilled-material attacks (acid, oil, water) never threaten the player. The player's
throw (`CaveRun.throwFlask(at:)`, CaveRun.swift:1757-1791) is an instant 3x3 spill with no flight;
the earlier `levitation-flasks` goal was dropped and its flask half merged as `flasks`.

## Scope
Assumptions, each a one-line revert: add a new `AttackMode` case for throwing and a new hostile
species with an original name carrying an acid flask; the throw has a flight, built as a
projectile with a per-material blueprint (`ProjectileBlueprint` primary material, gravity factor,
speed) that spills the flask contents on impact with the same 3x3 rule as the player's throw.
Wind-up is N = 30 ticks of line of sight before a throw. The thrower carries one flask
(`carriedFlask`) and throws it once: the throw sets `carriedFlask` to nil. What the creature does without a flask
(default: melee contact) is the delivery architect's choice, recorded in the Result.
- New mode and species touch `Creature.Kind`, the catalog, `WandPartDropTable` (exhaustive),
  `FixturePixels` colour, palette key, audio, save codes; update every consumer in this goal.
- Roster placement in one biome via `CaveBiomeRoster`, after level 3.
- Showcase scenario with MP4 evidence.
If one pass cannot finish, deliver the mode on a fixture creature first, then the species.
Out of scope: the player's flask throw, new spell materials.

## Acceptance
- A test places the thrower with line of sight and asserts a flask projectile spawns after N
  ticks, flies, and spills the flask's material around the impact cell.
- The spill is deterministic: two runs of the same seed give identical digests.
- A thrower killed before it throws drops exactly one flask through
  `LootTable.drops(for:carriedFlask:seed:)`; one killed after its throw drops none. Both tested.
- `SaveCodec.rulesVersion` is bumped; saves round-trip the new kind.
