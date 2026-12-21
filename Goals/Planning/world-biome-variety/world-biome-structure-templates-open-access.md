---
id: world-biome-structure-templates-open-access
title: Biome structure rooms that open into adjacent caverns
status: planning
priority: 47
complexity: 7
track: noita
depends: [world-biome-structure-templates]
blocked-by: []
areas: [generation]
runner: claude
group: world-biome-variety
---

## Why

`world-biome-structure-templates` ships sealed rooms only: the one-cell solid
ring has no opening and the room is reachable by digging. A reachable room
(a doorway, a ruined wall) lets a player walk into the architecture, which
the parent's goal text described and the first slice deliberately left out.

## Scope

- A variant of the stamping pass in which a room's ring has one opening that
  joins the room to an adjacent open cavern cell. The pass keeps its
  position between `sealHazards` and `enforceBorders`, so an opening is cut
  through the ring of a footprint that sits next to cavern space, not
  carved earlier.
- Placement for a variant additionally requires a ring cell with open
  cavern space behind it within a small, stated reach, and the room being
  reachable from the spawn through the existing open space once the opening
  exists. The check reuses the generator's spawn-to-goal connectivity method
  (the guarantee that spawn reaches goal) and must not break it; a candidate
  that would is rejected like any other infeasible center.
- Which structures are open is a seeded choice by the coordinate hash, stated
  in the pass. The refinement pass fixes how many of a world's rooms open and
  which template parts (doorway width, one ruined wall segment) the opening
  removes, and records the choice in PLAN.md.
- Hazard safety: the opening must not let any `CaveWorldGenerator.dangerous`
  material reach the interior in the opening's reach; the 1-cell margin of the
  parent becomes the rule for the opening side as well, and the refinement pass
  states what the room contains to be safe to enter.
- Sealed rooms remain available; worlds from configs without structure kinds
  stay byte-identical.
- Out of scope: new template motifs
  (`world-biome-structure-templates-second-motif`), loot or creatures in rooms,
  streamed worlds.

## Acceptance

- Over the seeds 42 and 1-8 at roster levels 1-8, at least one world has a
  room with an opening, and a test lists the open and sealed rooms per world.
- For every open room, a flood fill over the final grid's non-solid cells
  starting at the spawn reaches a cell inside the room; for every world the
  spawn still reaches the goal (the existing `testSpawnReachesGoal` property
  holds over the whole matrix).
- No opening lies within 6 cells of the spawn or goal, and no opening lies in a
  shaft, tunnel, vault, the spawn template or landing cells; each open room's
  footprint keeps the parent's placement rules.
- No dangerous material lies within the margin of an open room's interior or
  of its opening, and its interior cells stay unchanged for 120 ticks in a
  headless simulation (test over the matrix, the five worlds in which a hazard
  ate a ring before the parent's margin run 600 ticks).
- Same seed + size + config gives bit-identical placement and openings; a
  different seed changes at least one opening.
- If any generated roster world moves, `SimulationSnapshot.digestVersion` is
  bumped, the scenario fingerprints and replay goldens are re-recorded, and docs
  and PLAN.md describe the new state; otherwise the pins do not move.
- `swift test --parallel -c release` passes; tests for open rooms added.

## Result
