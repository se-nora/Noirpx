---
id: flask-throw-walls-and-spill
title: A thrown flask stops at walls and loses no liquid
status: todo
priority: 36
epic: player
depends: []
blocked-by: []
areas: [character, sim-rules, persistence-core]
runner: claude
complexity: 5
refinement-costs: 5.63
refinement-costs-architect: 1.88
refinement-costs-manager: 3.75
---

## Why
The flask is part of the survival kit in `PLAN.md`, and throwing liquid at the right
spot is a core Noita move. Today `CaveRun.throwFlask(at:)`
(`Sources/SimulationCore/Session/CaveRun.swift`) spills instantly at the pointer, at any
distance and through walls: it checks only the coordinate bounds. It empties the whole
flask but writes at most 9 cells of a 3x3, while `Flask.defaultCapacity` is 16, and
occupied cells use up their share. At least 7 cells of a full flask vanish, and a throw
at rock loses most of it.

## Scope
Range and landing:
- The landing cell is found by a line walk from `character.cameraCenter` toward the aim.
  It ends at the aim, after a named maximum range (`flaskThrowRange`, 48 walk steps,
  Chebyshev distance), or on the last open cell before a blocking one. The range does not
  depend on the view size.
- Blocking means materials that block the character (solids and powders) and anything
  outside the world extents. Liquids, gases and fire do not block; creatures, debris and
  rigid bodies are ignored.
- A diagonal step needs at least one of its two side cells open (the rule `debrisFlight`
  applies). Neither the existing creature line of sight nor the projectile collision walk
  fits: one lacks the diagonal check, the other stops at steam and puddles.
- The landing cell may lie inside the player's body (standing against a wall).

Spill:
- A deterministic 4-connected search from the landing cell (neighbours down, left, right,
  up), bounded to Chebyshev radius 8. It passes through non-blocking cells, never crosses
  blocking ones, and places liquid only in free cells.
- A free cell is empty, inside the world extents, outside the player's body and not
  already the target of a single-cell command queued for the next tick (so a pour or a
  second throw in the same tick loses nothing).
- Several liquids go out in ascending `rawValue`, nearest cells first, as today.
- A cell leaves the flask only when its command is queued, within what the next tick's
  command budget can still take (see how `StreamedRun` budgets spell cells). All guards
  run before the flask changes: today `pourAll()` empties it before the tick-overflow
  check.
- Cells that find no room stay in the flask. With at least one cell placed the throw
  returns true and emits one audio event at the landing cell; with none it returns false,
  emits nothing and leaves the flask unchanged. Aiming into a wall is not a failure: the
  flask lands in front of it. The doc comment that says the flask becomes empty changes.
- The frozen gate stays.

Around it:
- The landing walk and the spill-cell search live in a small internal pure helper
  (for example `Session/FlaskSpill.swift`) taking "blocks" and "is free" as closures, so
  a creature can use it; `CaveRun` keeps the flask, the budget and the enqueue.
- Bump `SaveCodec.rulesVersion` by one (same seed and commands give a different state, so
  older run saves are refused, no migration). Update the tests and docs that pin the
  number. Save layout and `digestVersion` stay.
- The showcase needs a scripted throw: a throw scenario action, a way to start with a
  filled flask, rejection in streamed scenarios and an error when a scripted throw is
  refused.
- `creature-flask-throwers` still describes "the same 3x3 rule as the player's throw",
  which this goal removes; its throw should use the helper. If it has landed first, move
  it onto the helper here.
- `player-fluid-actions-gated` edits the neighbouring collect and pour guards; whichever
  lands second takes the other's change.
- Tests derive positions from `cameraCenter` and the body size, not fixed numbers
  (`larger-witch-body` changes the body). An existing throw test that lacks room in
  generated terrain moves to an authored world.
- Non-goals: an arcing or visible flying flask (deliberately left out by the dropped
  `levitation-flasks`), collect and pour reach, flask capacity, drinking and stains, and
  protecting placed cells from a spell queued later in the same tick.

## Acceptance
Each point is covered by a test unless it names another artifact.
- A full flask thrown into open air gives 16 liquid cells after one tick and is empty.
- Aimed behind a wall: no liquid appears beyond it, and the audio event's impact is the
  last open cell before it.
- Two blocks touching only diagonally stop both the flight and the spill.
- Aimed past the range in open air: the landing is exactly 48 steps away and every spilled
  cell is within 8 of it.
- A closed pocket with room for K cells, fewer than the flask holds: K cells are placed,
  the rest stay in the flask, nothing appears outside the pocket.
- No free cell in reach: returns false, no audio event, flask unchanged.
- Thrown while touching a wall: no liquid in the player's body or beyond the wall.
- Cells placed plus cells held stays equal to the starting count for each material: with
  two liquids and too little room, with a pour and a throw or two throws in one tick, and
  with the next tick's command budget nearly full.
- A throw is not stopped by steam or water on the way.
- A frozen player's throw is still refused with the flask unchanged.
- The same seed and inputs give the same digest twice.
- `SaveCodec.rulesVersion` is bumped and a save with the previous number is refused.
- A showcase scenario throws a flask at a wall with open space behind it; a test shows the
  spill lands on the near side within the time box, and its fingerprint is recorded.
- `docs/interfaces/cave-world-and-cave-run.md` states the range, blocking, diagonal,
  spill, remainder, return-value and audio rules.

## Result
Written at delivery.
