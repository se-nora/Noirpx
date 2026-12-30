---
id: brush-large-radius-tick-cost
title: Measure and bound the tick cost of the largest held brush
status: todo
priority: 40
complexity: 8
epic: performance
depends: [brush-held-tick-cost]
blocked-by: []
areas: [sim-engine, perf]
runner: claude
refinement-costs: 5.20
refinement-costs-architect: 1.76
refinement-costs-manager: 3.44
---

## Why

The paint tool offers radius 128 (`BrushShape.maxRadius`), and holding it is a
material painting action in a living material world (PLAN.md pillar 1) that
must stay at a steady 60 ticks a second (pillar 7). `SimBenchmark --held-brush`
measures radii up to 16. At radius 16 the `prelude` pass, which holds the brush
write, takes about 3.4 million instructions per tick against about 0.02 million
with no brush, roughly 4,200 per cell of the disk. Scaled by area, radius 128
would be about 215 million, over the tick-work bound of 79,200,000 instructions.
The other passes, scaled per painted cell from the radius-16 figures, could
exceed the bound too. Both are extrapolations, not measurements.

The bound counts the instructions of all threads during the advance only. Going
over it does not by itself prove a missed frame.

## Scope

One delivery, in this order.

**1. Arms.** Add `sand_r128` and `water_r128` to `SimBenchmark --held-brush`
(`Sources/SimBenchmark/HeldBrushBenchmark.swift`). The four existing arms, their
cursor (`heldBrushCursorOffset`) and their digests stay as they are.

The new arms need their own cursor rule. The existing offsets (30 to 54 cells)
would put the character inside a radius-128 disk, and water painted there sank
the character to the exit in the radius-16 work. The disk is 255 rows tall and
the benchmark world is 256, so the cursor row decides how much of it is in the
world (the simulated region covers the whole world and does not clip it).

- Both arms play all 600 ticks, and on every tick at least 90% of the disk's
  cells are inside the world and the region. Each arm prints its smallest share.
- Prefer a cursor that keeps the disk clear of the character's body. If no such
  cursor meets the rule above, run these two arms with no character input. If
  that fails too, stop and report it: do not shrink the radius or shorten the
  run.
- `## Result` says which cursor was used and which candidates were rejected.
- The existing check that the cursor disk stays clear of the body assumes a
  reach of 15 cells; make it follow the arm. Tests of the new arms use few
  ticks.

**2. Baseline.** Record the new arms before touching engine code.

**3. Brush write, only if triggered.** If a radius-128 arm is over the bound and
its `prelude` P95 is at least 19,800,000 (a quarter of the bound), reduce the
cost of the brush write (`fillBrushRows`, `writeBrushCell` and what they call in
`Simulation.swift`) without changing any result. Candidates: do the clip test,
chunk lookup, stamp, counts and wake once per row and chunk; skip the array
writes of a repaint that changes nothing. Keep the change only if it at least
halves the `prelude` P95 of each triggered arm; otherwise revert it and record
the figures.

A skip is not a plain no-op today. A repaint resets heat and burning, keeps
motion only for the same non-empty material, stamps the cell, wakes the chunk
and its neighbours (in an order that matters, and never a missing chunk), flags
external writes for streamed residency, and marks a moving cell's chunk as
changed. Indestructible cells return before the stamp and wake, and erasing can
free a chunk in the middle of a fill. Cast commands share `writeBrushCell`.

**4. Other passes.** If any other pass keeps an arm over the bound (material
passes, table commit, chunk sleep, snapshot assembly, run logic), name it and
add a follow-up file in `Goals/Planning/`. Do not fix it here.

Out of scope: material-pass work, brush shape, radius limit or controls, a fast
drag that adds a swept segment in the same tick (not measured; say so in
`## Result`), the explosion brush, the streamed world, rendering and device
figures. No showcase scenario: performance only.

## Acceptance

- [ ] `.build/release/SimBenchmark --held-brush` prints all six arms and exits 0.
      Both radius-128 arms play 600 ticks and print a smallest in-world,
      in-region share of the disk of at least 90%.
- [ ] The four existing arms end on the same digests as at the branch base.
- [ ] A test compares the benchmark's painted-cell count with the cells a
      radius-128 stroke actually changes, and a test gets equal digests for the
      radius-128 arms on 1 and 4 workers.
- [ ] `## Result` gives P50 and P95 instructions and the per-pass rows of both
      radius-128 arms from three runs before (and three after, if engine code
      changed), with the load averages saved in the run files.
- [ ] Every radius-128 arm is within the bound, or each pass still keeping it
      over is named and has a follow-up file in `Goals/Planning/`.
- [ ] If the brush write changed: each triggered arm's `prelude` P95 is at most
      half the baseline; all six arms' digests equal those from before the
      change; replay goldens, scenario fingerprints and save tests pass with
      nothing re-recorded.
- [ ] If the brush write changed: a test compares it with writing the same cells
      one by one on full state (cells, motion, heat, dirty rects, stamps,
      acting-cell counts, neighbour wakes, dirty chunks), covering repaint,
      heated and burning, moving and indestructible cells, erase to empty, chunk
      edges, negative coordinates, the body exclusion, the clip and an
      unallocated chunk.
- [ ] README.md lists the new arms.
