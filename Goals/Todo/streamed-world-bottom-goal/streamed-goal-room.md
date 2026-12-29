---
id: streamed-goal-room
title: A goal room at the bottom of the continuous world
status: todo
priority: 23
complexity: 5
runner: claude
track: noita
depends: [streamed-descent-survivable-route, larger-witch-body]
blocked-by: []
areas: [worldgen, streaming]
group: streamed-world-bottom-goal
---

## Why
PLAN.md pillar 4 (descent and run structure). The streamed world's deepest band
ends in a plain 8-cell rock border that the guide corridor runs straight into.
This goal gives the bottom a place to arrive at; `streamed-run-won-ending` makes
arriving there win the run.

## Scope
Decided in refinement from reading the code, not from running it.

- A `.sanctuaryWall` room on the guide corridor at the bottom of band 7: open to
  the corridor through its ceiling, closed floor just above the bottom border,
  clear of the band 7 gallery. A visible landmark made of existing materials
  (for example a crystal plinth) tells the player this is the end.
- Planned once per generator and read by both `material(at:)` and
  `materials(in:)`, as the sanctuary rooms are. It is its own type and property
  (for example `goalRoom` in a new `World/StreamedGoalRoom.swift`), not an eighth
  entry in `sanctuaries`: an eighth entry would heal, show the Sanctuary label,
  take a heal bit and later get shop stock and perks.
- The rules that respect rooms include it: pocket exclusion, creature start
  clearance (`StreamedCreatureSpawn.swift`) and territory exclusion
  (`TerritoryGenerator.swift`).
- A landing inside the room costs no fall damage, as in sanctuaries
  (`StreamedRun`).
- The survivable route (`streamed-descent-survivable-route`) keeps holding: its
  last ledge leads to the room's ceiling opening, and its walk-only test ends on
  the room floor.
- `terrainVersion` goes up by one: older streamed saves are refused with the
  existing error. No migration. Re-record the streamed fingerprints and pins,
  saying why each moved.
- One time-boxed streamed showcase scenario; update
  `docs/interfaces/world-streaming.md` and `docs/interfaces/save-format.md`.
- Non-goals: any run outcome, HUD or app change, healing, shop, a boss or gate,
  moving the corridor, new materials, Cave Run.

## Acceptance
- A test over at least 16 seeds, including 351, 7 and `0x5717_EA3D_0000_0011`,
  finds the room in band 7, above the border and clear of the gallery, with a
  path the character's full-size body fits from the corridor to the room floor.
- The walk-only route test ends with the character standing on the goal room
  floor with 0 fall damage over the whole way down.
- `material(at:)` equals `materials(in:)` over rectangles that cross the room's
  chunk edges.
- No pocket lies in the room's clearance, and no creature or territory is planned
  in or near it.
- Digging and blasts leave the room shell unchanged.
- Generated cells outside the room, its clearance and the route ledge leading to
  it are unchanged at sampled rectangles.
- A streamed save with the previous `terrainVersion` is refused with the existing
  error; Cave Run goldens, fingerprints and saves are unchanged.
- A showcase shows the character entering the room; the rendered MP4 is opened
  and described.
- The streaming benchmark stays within its budgets.

## Result

Written at delivery.
