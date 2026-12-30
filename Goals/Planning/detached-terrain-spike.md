---
id: detached-terrain-spike
title: Spike what terrain does when it is cut free
status: planning
priority: 40
complexity: 8
track: noita
depends: []
blocked-by: []
areas: [benchmarks]
runner: claude
---

## Why

PLAN.md pillar 1 (living material world). Rock or wood cut loose by digging or a
blast stays hanging in the air. Free-floating rock is removed only while a Cave
Run world is generated (`CavernGenerator`, pieces under 48 cells); nothing does it
during play, and no open goal changes that. The cave-in of `world-dynamic-events`
is a scheduled event, not a consequence of what the player cut.

What it costs to find a loose piece in a chunked fixed-tick world is unknown, and
what the piece should then do is a choice for the project owner.

## Scope

A prototype outside the shipping tick path that compares:

1. the piece stays floating, as today;
2. it crumbles into loose powder (say whether sand serves or a rubble material is
   needed);
3. it falls as one piece and keeps its shape and materials. `RigidBodyEntity` is
   a box without materials, so state what a shaped body would need.

Loose pieces are found by a bounded search around the cells removed in that tick,
with a cap per tick. A piece larger than the cap, or one that touches a chunk that
is not resident, counts as attached. Cover rock and wood.

Out of scope: shipping any of it, save format changes, damage from falling pieces
(`rigid-body-impact-damage`), drawing box bodies (`draw-rigid-bodies`), partial
collapse from stress or weight.

## Acceptance

- Each option runs on the same authored scenes (a ledge blasted off, a boulder dug
  free, a wooden beam cut through) and gives synced video.
- The prototype gives identical digests in repeated runs and at different worker
  counts.
- The added time per tick, p50 and p95, is measured for a quiet scene and for a
  worst-case blast, next to the unchanged baseline.
- A test or measured case shows what happens at a chunk border, beside a chunk that
  is not resident, and with a piece above the cap.
- Shipping digests and scenario fingerprints are unchanged.
- `docs/comparisons/detached-terrain-spike/index.html` with `overview*.png` follows
  the spike page rules in `AGENTS.md` and gives a recommendation.
- `## Result` lists the implementation goals each option would need and ends with
  the owner question and its numbered choices.
