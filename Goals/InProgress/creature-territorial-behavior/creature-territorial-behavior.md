---
id: creature-territorial-behavior
title: Creature territorial behavior: patrol and defend
status: inprogress
priority: 25
complexity: 3
track: noita
depends: [creature-pathfinding-unblock, territory-component, territorial-patrol, territorial-aggro]
blocked-by: []
areas: [creature-ai, entities]
group: creature-territorial-behavior
---

## Why

Implements project owner feedback: "world feel more alive as things happen when player is there" and "prioritize close chunks, update far chunks on demand." Patrol and defence are emergent, chunk-local, parallelizable, and builds on `creature-pathfinding-unblock` (chunk-grid A* chase and waypoints). Simpler than full factions system, higher surprise factor than static traps.

## Scope

- `TerritoryComponent` for creatures: center (ChunkPosition), radius (chunks), patrol waypoints (4-8 per territory)
- Patrol behavior: creatures follow waypoints when player > 2 chunks away
- Aggro radius: chase player when inside territory
- Spawn weight tuning: territories don't overlap excessively, capped creatures per territory
- Deterministic: territory centers and waypoints derived from world seed + chunk coords
- Reads published snapshot; never mutates terrain

Sub-goals (must all merge before this parent dispatches):
- `territory-component` — TerritoryComponent struct + deterministic territory generation from seed
- `territorial-patrol` — patrol waypoint-following when player is far
- `territorial-aggro` — aggro-radius chase when player enters territory

Out of scope: infighting and the faction system (`creature-factions-and-packs`), boss arenas, social behaviors, quest-giving NPCs.

## Acceptance

- [ ] All three sub-goals merged: territory-component, territorial-patrol, territorial-aggro
- [ ] Creatures patrol territory when player > 2 chunks away (deterministic waypoints)
- [ ] No sim-thread contention with pathfinding (per-tick path search capped)
- [ ] Deterministic replay: same seed + inputs = identical territory behavior
- [ ] Spawn distribution respects territory caps; no territory overlaps spawn pad or sanctuary
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds

## Result

Closing pass for the parent goal (tests and docs; nothing under `Sources/` changed). The three sub-goals (`territory-component`, `territorial-aggro`, `territorial-patrol`) are merged.

- New `StreamedTerritoryPatrolRunTests.testTerritoryMemberPatrolsChasesInsideAndResumesPatrol`: one territory member over 450 ticks. It wanders from tick 120, patrols toward its waypoint while the player is far, chases every tick while the player stands in the territory (ticks 200 to 229) with `patrolStep` unchanged, chases until the give-up at tick 289, and steers again at tick 296. Two runs have equal per-tick digests.
- New `StreamedTerritoryPatrolRunTests.testStreamedTerritoryBehaviorUsesNoPathing`: no creature holds a path goal or a path over the whole run, and a control shows the chasing member would request one. Streamed runs search no paths, so the per-tick search cap (`Pathfinder.defaultMaxSearchNodesPerTick` = 250) applies to Cave Run only; its cap tests (`CreaturePathfindingTests.testLongSearchDoesNotStarveOthers`, `PathfinderTests`) stay the evidence there.
- `docs/interfaces/world-streaming.md` and `PLAN.md` state that territorial patrol and defense are steering, not path search.
- Checks: `StreamedTerritory|TerritoryGenerator` filter 60 passed; `scripts/checks.sh --quick` exit 0 (xctest 3443 passed, 47 skipped; swift-testing 32 passed; warning gate clean). Reviewer APPROVE, tester PASS, PO ACCEPT.
- No showcase scenario: tests and docs closing pass. QA skipped: areas `creature-ai`/`entities`, no AppleHost, Xcode, GamePresentation or `.metal` path in the diff, reviewer APPROVE plus tester PASS give command evidence per criterion.

Unverified: frame cost of territory behavior (`territorial-aggro-cost-measure`); patrol over real walkable terrain after a chase (the scripted member stands at a ledge end, so its first steering tick after the give-up is a blocked skip; `territorial-patrol-real-terrain`); iPhone; how patrol and defense look and feel in play; the full release test run and the Xcode macOS Debug build run at delivery by `merge-goal.sh`. Inherited from `territory-component`: waypoints can lie inside rock; memberships rebuilt after a save restore can differ from those before it.
