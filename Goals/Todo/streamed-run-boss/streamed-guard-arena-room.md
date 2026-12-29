---
id: streamed-guard-arena-room
title: A guard arena above the streamed goal room
status: todo
priority: 24
complexity: 7
track: noita
depends: [streamed-goal-room, boss-arena-daily-seeds]
blocked-by: []
areas: [worldgen, streaming, app-host]
runner: claude
group: streamed-run-boss
---

## Why
The streamed world needs a closed place for a guard fight that cannot be dug
around. The room directly above the goal room is that place: the goal room's
shell cannot be dug. PLAN.md pillar 4.

## Scope
- A new plan type beside `StreamedSanctuary`, planned once per generator from
  the seed and read by both `material(at:)` and `materials(in:)`.
- The room sits on the guide corridor at the bottom of band 7, directly on top of
  the goal room and clear of the band's gallery. Its shell is `.sanctuaryWall`,
  which cannot be dug or blasted.
- The ceiling opening is on the corridor cells. The floor opening leads into the
  goal room's ceiling opening and does not line up with the ceiling opening, so a
  falling witch lands on the arena floor.
- Starting size about 104 x 56 cells inside (untested first values). The room
  must fit the guard's body (the current boss size on `main`, or `facetRegent` if
  `boss-as-creature` landed) and the 576 x 576 simulated region around the player.
- This goal leaves the floor opening open; `streamed-guard-encounter` seals it
  together with the rule that opens it.
- The plan exposes the interior, both openings, the guard's home, the add spots
  and the reward spot, each with clear space and floor for its body.
- Pockets, planned creatures and territories stay out of the room. The survivable
  route (`streamed-descent-survivable-route`, if landed) continues through the
  arena to the goal room.
- `noirpx.settings.debug.streamedRun` and `--streamed-run` accept a new start,
  `arena`, just above the ceiling opening. Add the route
  `scripts/headless-states/streamed-arena.script` and its line in
  `docs/game-states.md`.
- Raise `StreamedWorldGenerator.terrainVersion`. Older streamed saves are
  refused; the save layout does not change.
- Docs: `docs/interfaces/world-streaming.md`,
  `docs/interfaces/host-and-input.md`, and a `PLAN.md` decision on the location.
  Rejected: a band boundary (sanctuary rooms are there and the rock around an
  arena can be dug) and a room beside the corridor with Cave Run's template
  (`BossArenaPlacer` works on Cave Run grids and the template enters from the
  side).
- Non-goals: guards, sealing, reward, health bar, any change to Cave Run's arena
  or the win rule.

## Acceptance
- On the five daily seeds (`DailyWorld.seeds`) the room is inside the world, touches the goal room, overlaps
  no gallery or sanctuary room and holds no pocket or planned creature.
- The arena's floor opening is the only way into the goal room: with every
  diggable cell treated as open, no other path from outside reaches it.
- `material(at:)` equals `materials(in:)` over the whole room and its borders,
  including chunk edges. Digging and the largest blast leave the shell unchanged.
- A test with real character movement enters from the corridor, lands alive on
  the arena floor and walks on into the goal room, which still wins the run. The
  walk-only route test still ends on the goal room floor with 0 fall damage.
- Same seed, same room, on one and on several workers.
- The `arena` start works, an unknown start is still refused,
  `goto streamed-arena` passes in `HeadlessStateRouteTests`, and its PNG is
  opened and described.
- The existing `streamed-won` route and showcase scenario still reach the win;
  update them if their start now lies inside the arena.
- A showcase scenario shows the witch dropping into the arena; a frame is opened
  and described.
