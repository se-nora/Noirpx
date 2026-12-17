---
id: territorial-patrol
title: Patrol behavior between territory waypoints
status: inprogress
priority: 25
complexity: 5
track: noita
depends: [territory-component]
blocked-by: []
areas: [creature-ai, entities]
runner: claude
group: creature-territorial-behavior
---

## Why

Creatures patrol their territory when the player is more than 2 chunks away, making the world feel alive and reactive without requiring full factions or social AI.

## Scope

- Patrol state integrated into `Creature.State` (or reuse `wander` with waypoint targets)
- Creatures follow territory waypoints in deterministic order when player > 2 chunks away
- Uses existing `CreatureMovementStepper` for movement (ground, hopper, etc.)
- Waypoint progression: advance to next waypoint when within 1 cell, loop back to first
- Player proximity check: if player enters 2 chunks, interrupt patrol and switch to chase/aggro (see territorial-aggro)
- Reads published snapshot; never mutates terrain

Out of scope: aggro chase logic (see territorial-aggro), infighting (see creature-factions-and-packs).

## Acceptance

- [ ] Creature assigned to a territory patrols its waypoints when player > 2 chunks away
- [ ] Patrol waypoints are visited in deterministic order and loop
- [ ] Patrol interrupts when player comes within 2 chunks
- [ ] Uses existing stepper (no new movement code)
- [ ] Deterministic: same seed + inputs = identical patrol routes
- [ ] `swift test --parallel -c release` passes for new tests
- [ ] Xcode macOS Debug build succeeds

## Inherited from creature-pathfinding-waypoints

The text above predates the delivered follower; where they differ, this holds.

- The follower (`Sources/SimulationCore/Session/CreaturePathing.swift`,
  `Creature.requestPath` / `advanceAlongPath`) runs only in `.chase`;
  `requestPath` drops path state in wander and idle. Extend it to the patrol
  state instead of adding a second follower.
- Only ground-walking non-turret creatures follow paths, and only in Cave Run.
  `ChimeWarden` is not a `Creature`.
- Ground walkers change height by one-cell hops only; a waypoint on another
  height can be unreachable and falls back to horizontal stepping.

## Result

Territory members that are ground walkers now patrol their territory waypoints
inside the `.wander` state when the character is more than 128 cells (two
chunks, Chebyshev, centre to centre) away. No new `Creature.State`. The target
is `territory.waypoints[(Int(id % count) + patrolStep) % count]`; the existing
`GroundWalkerStepper` does the walking. Within 128 cells or while chasing, the
stored target is kept and used again afterwards.

Deviations from the goal text, all deliberate (PO brief):
- The path follower is not used. The text "Extend it to the patrol state
  instead of adding a second follower" (above, lines 46-47) was not followed:
  steering lives in `.wander`, ground walkers only, via the existing stepper.
- Arrival is horizontal only (`abs(center.x - target.x) <= 1`); height is
  ignored. The stepper never changes a row, so a wall, ledge or row change
  blocks the member, which then skips to the next waypoint on that tick.
- `patrolStep` is session-only, not saved, not in `Creature.==`, and folded per
  member into the streamed creature digest (five-word fold).

Evidence: `swift test --filter` StreamedTerritoryPatrol 26 passed, aggro and
assignment 22 passed, replay/CaveRun/save group 263 passed, scenario and
fingerprint group 12 passed; `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick`
exit 0 (3438 xctest + 32 swift-testing passed, 0 warnings). Reviewer APPROVE at
ba9d0490c; QA PASS. The streamed golden digest 0x1a557ff4eeabb9ed did not
move (its 400-tick replay has no territory members). Scenario fingerprints
that moved: guide-corridor-descent, streamed-creature-encounter,
streamed-fall-death, streamed-fall-then-hazard, streamed-sanctuary-crossing,
streamed-territory-aggro (digest fold only); streamed-band-boundary (fold plus
behaviour); new streamed-territory-patrol. No Cave Run fingerprint moved.

Showcase: `streamed-territory-patrol` (seed 4, band 5, scuttler id 2, 152
ticks), MP4 at `.goal/showcase/streamed-territory-patrol.mp4`. Its
waypoint lies on the default wander-direction side, so the scenario cannot tell
patrol from plain wander (the unit tests do); the visible walk is only 8 cells
(37 to 29) after 120 idle ticks, and nobody viewed the video pixels.

Unverified: `--full` checks, xcodebuild and an app launch were not run by the
tester (delivery runs them); the real-terrain integration run records 0
arrivals and 52 blocked skips, so arrival is covered only by flat-floor unit
tests; patrol of hoppers, burrowers and flyers is not implemented; there is no
hysteresis at the 128-cell boundary; no iPhone or performance measurement.
