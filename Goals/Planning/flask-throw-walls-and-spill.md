---
id: flask-throw-walls-and-spill
title: A thrown flask stops at walls and loses no liquid
status: planning
priority: 36
track: noita
depends: []
blocked-by: []
areas: [character]
runner: claude
complexity: 4
---

## Why
`CaveRun.throwFlask(at:)` (`Sources/SimulationCore/Session/CaveRun.swift`) spills
instantly at the pointer, at any distance and through walls: it checks only the world
bounds. It empties the whole flask but writes at most 9 cells of a 3x3, while
`Flask.defaultCapacity` is 16, and occupied cells consume their share. At least 7 cells
of a full flask vanish, and a throw at rock loses most of it.

## Scope
- The landing point is found by walking the line from the character toward the aim. It
  stops before the first blocking cell and at a named maximum throw range (48 cells is a
  proposal; planning checks it against the view).
- Every spilled cell goes into an empty cell found by a bounded, deterministic search
  outward from the landing point, without crossing blocking cells.
- Cells that find no room stay in the flask.
- The frozen gate and the throw audio event stay; the event's impact position is the
  landing point.
- `creature-flask-throwers` plans to spill "with the same 3x3 rule as the player's
  throw". If it has landed, share one spill rule with it; if not, leave a helper it can
  use and update its text.
- `player-fluid-actions-gated` edits the neighbouring collect and pour guards;
  whichever lands second takes the other's change.
- Planning decides whether the rule change needs a `SaveCodec.rulesVersion` bump.
- Non-goals: an arcing or visible flying flask (deliberately left out by the dropped
  `levitation-flasks`), collect and pour reach, flask capacity, drinking and stains.

## Acceptance
- A test throws a full flask into open air: 16 liquid cells appear and the flask is
  empty.
- A test throws at a point behind a wall: no liquid appears beyond the wall.
- A test throws past the maximum range: the spill is within range.
- A test throws into a space with room for fewer cells than held: placed plus remaining
  equals the starting count.
- The same seed and inputs give the same digest twice.
- A showcase scenario throws a flask at a wall (adding the flask scenario step it needs),
  with the fingerprint recorded.
- `docs/interfaces/cave-world-and-cave-run.md` states the landing and spill rules.

## Result
Written at delivery.
