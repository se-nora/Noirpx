---
id: cut-free-terrain
title: Terrain that is cut free no longer hangs in the air
status: planning
priority: 40
complexity: 8
epic: materials
depends: [detached-terrain-spike]
blocked-by: [nora-decision-cut-free-terrain]
areas: [sim-engine, sim-rules, persistence-core, sandbox-scenarios]
---

## Why

PLAN.md pillar 1 (living material world). Rock or wood cut loose by a blast, a dig,
acid, burning or melting stays hanging in the air. `detached-terrain-spike` measured what
finding such pieces costs and compared what they could do:
`docs/comparisons/detached-terrain-spike/index.html`. What they should do is the project
owner's choice.

## Scope

Written for choice 3 of the Blocked section. Choice 1 drops this goal. The refinement
pass after the answer fits the scope to it and splits the goal where one pass cannot
deliver it.

For choices 2, 3 and 4, the search:

- Workers record the removed static cells, merged in rank order. One serial search with
  its own `TickPass` case runs before rigid bodies. The pending search positions are new
  state in snapshots, digests and saves.
- Limits from the spike: `maximumPieceCells` 256 and `maximumVisitedCellsPerTick` 2048. A
  search cut off by the tick's budget is dropped without a verdict; its seed and all later
  seeds are searched first on the next tick, in order. The spike calls these numbers not
  firm and measured them with a stand-in for collecting the cells, so measure them again
  with the real collection in a full cave.
- Look at the two things the spike saw and did not trace: debris cells left hanging after
  the ledge crumbles, and the boulder's pool still changing when the run ends.
- Decide about the gaps the page lists: powder flowing out from under a piece starts no
  search, a piece attached through an inactive chunk is not searched again when the chunk
  wakes, and settling ice and permafrost use search budget.

Then, by choice:

- 2: a loose piece becomes sand, wood included.
- 3: a loose piece becomes sand, and its wood becomes coal. A table names what every
  static material turns into; metal, glass and pitch became sand in the spike.
- 4: a loose piece falls with its shape and materials: a cell payload, mask collision,
  snapshot and digest fields, saving it in flight, and drawing it. Blasting and digging it
  in flight and its contact with the player and creatures are a goal of their own. No
  rotation, and one cell under an edge stops the whole piece. `rootwall-spell` then needs
  another look at its foothold and its walls in open air.

Out of scope: a rubble material for 2 and 3 (a later goal when sand looks wrong), damage
from falling pieces (`rigid-body-impact-damage` has the contact rule), collapse from
weight or stress.

## Acceptance

For choice 3; the refinement pass completes this list.

- A ledge blasted off, a boulder dug free and a beam cut through come down in tests, and a
  piece above the cap stays.
- One test per cause (blast, dig, acid, burn-out, melting) brings a piece down.
- The same seed and inputs give the same digest with 1, 2 and 4 workers, and after saving
  and loading with search positions pending.
- Every cell of a piece is accounted for: static cells before equal cells converted.
- The added time per tick is measured in a quiet cave and on the worst blast, with the real
  collection of removed cells.
- A showcase scenario shows the three scenes.

## Blocked

What should terrain do when it is cut free?

1) Stay floating, as today. Nothing is built and this goal is dropped.
2) Crumble into sand, wood included.
3) Crumble into sand, with wood turning to coal (recommended).
4) Fall as one piece, keeping its shape and materials.

The numbers are those of the comparison page.

Why 3: it needs far less new machinery than 4, and wood leaves coal behind instead of sand. The coal is dark and hard to see in the demos.

Cost: 1 adds nothing. 2, 3 and 4 add about the same time per tick, 0.6 to 0.7 ms at the moment of a blast and 2.6 to 3.2 ms in a quiet cave. Most of the quiet-cave time is the prototype's makeshift way of finding removed cells, which the real version replaces. The numbers come from a busy Mac and are rough.

What you will notice with 2, 3 or 4:

- Only pieces of up to 256 cells come down. A larger overhang or section of wall stays in the air.
- Terrain that already floats in new worlds comes down at the first dig or blast that removes one of its cells, and now and then without you, when acid or fire removes one.
- With 2 and 3, loose metal, glass and pitch also become sand, unless you want another rule for them.
- With 4, pieces do not rotate, and one cell under an edge stops the whole piece. It is the most work: at least two goals.

Not known yet: how any of them plays, the cost on an iPhone, the real cost of recording removed cells, and what 4 adds on top.
