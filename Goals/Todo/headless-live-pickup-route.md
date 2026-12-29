---
id: headless-live-pickup-route
title: Headless route that shows a live pickup
status: todo
priority: 60
complexity: 5
track: tooling
depends: []
blocked-by: []
areas: [tooling, app-host, sim-engine]
runner: claude
refinement-costs: 0.39
refinement-costs-general-purpose: 0.36
refinement-costs-manager: 0.03
---

## Why

No route in `scripts/headless-states/` produces a drop (pickups come only from
creature deaths, `CaveRun.appendPickup`,
`Sources/SimulationCore/Session/CaveRun.swift` line 945), so visual checks cannot
judge pickups in the running app. The `pickup-save-state` delivery resumed a run
that held none and recorded its visual check UNVERIFIED for that reason; wand
part drops (`wand-part-loot-drops`) and `wand-part-pickup-feedback` need the same
evidence. Reachable, checkable game states serve the verification discipline.

## Scope

- A headless-only command that places a live pickup next to the character,
  following the pattern of `grant-gold`
  (`AppleHost/Headless/HeadlessCommand.swift` line 235,
  `HeadlessSession.swift` line 213, `GameModel.grantHeadlessGold` line 1424,
  `InputSlot.grantGold`, `SimulationWorker.swift` line 429): for example
  `spawn-pickup gold|flask`, refused with a failure message outside a played Cave
  Run. It reaches `CaveRun` through a run-control worker command and a small
  `CaveRun` method that calls `appendPickup`; simulation rules, loot tables and
  pickup behavior do not change.
- Place it beyond `goldCollectRadius` of the character's body and inside the
  view, resting on the ground, so it is neither collected at once nor offscreen;
  a pickup lives `PickupEntity.lifetimeTicks` = 1800 ticks (30 s), so the route
  captures within that.
- A route `scripts/headless-states/pickup.script` (seed 42 like `cave-run`) that
  ends with the uncollected pickup on screen, listed in `docs/game-states.md`
  (route table and the "Know where you are" notes, with how to read the pickup
  from `state` if it is exposed there; otherwise from the PNG).
- `HeadlessStateRouteTests` covers the new route and the command's refusal.
- Non-goals: wand-part pickups, the save UI, any change to `SaveCodec`.

## Acceptance

- `scripts/noirpx-headless goto pickup` reaches the new state and its PNG shows
  at least one live pickup (capture opened and described in `## Result`).
- The command fails with a clear message on the title screen and in the
  sanctuary (tested).
- Saving in that state (pause, save and quit) and resuming through Continue
  shows the same pickup in the same place, with before and after captures, within
  the pickup's remaining lifetime.
- No change under `Sources/SimulationCore` other than the injection method, and
  the golden digests of existing replays are unchanged.

## Result

Written at delivery.
