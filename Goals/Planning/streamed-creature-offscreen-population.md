---
id: streamed-creature-offscreen-population
title: Keep streamed creatures from appearing inside the view
status: planning
priority: 35
complexity: 6
track: noita
depends: [streamed-creature-simulation]
blocked-by: []
areas: [creature-ai, entities, streaming]
group: world-streaming-creatures
runner: claude
---

## Why
A planned creature appears when its chunk enters the simulated region, and that
edge often lies inside the camera view, so the player watches creatures pop in
and vanish (see "Edge pop-in" in `docs/interfaces/world-streaming.md`). The
world should look as if its creatures were already there. Serves PLAN.md
pillar 3 (Hostile caves).

## Scope
- Choose between spawning from a wider ring than the one creatures step in,
  withholding a spawn while its body would overlap the view, or a wider
  simulated region, with the measured cost of each.
- Non-goals: creatures that follow the player across unloaded chunks, saving
  creature state.

## Acceptance
- A test on a scripted streamed traverse shows no creature body overlapping the
  camera's visible cell rectangle on the first tick it is published.
- A creature does not vanish inside the visible rectangle, or the remaining case
  is counted by a test and documented.
- The existing lifecycle tests (no duplicates, kills stay dead, caps) pass, and
  a moved streamed golden is re-pinned only if the change intends it.
- `docs/interfaces/world-streaming.md` describes the new behaviour.
