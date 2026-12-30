---
id: creature-tick-material-closure-copy
runner: claude
title: Stop the creature tick copying the Simulation on each cell read
status: todo
priority: 40
epic: performance
depends: []
blocked-by: []
areas: [sim-engine, creature-ai]
complexity: 3
refinement-costs: 5.71
refinement-costs-architect: 2.08
refinement-costs-manager: 3.63
---

## Why

PLAN.md asks for 60 ticks a second in a world much larger than today's, and the
creature step is inside every tick. It may copy the whole `Simulation` value
each time a creature reads a cell: `CreatureTick.advance` passes its `inout
simulation` as an ordinary argument to `cells.material(at:in:)`. A copy is a
run of retains and releases, not a copy of the chunk cells, and its cost would
grow with the number of creatures, their body size, sight lines and path
searches. Cave Run and the streamed world share this code.

Neither the copy nor its cost is measured. The only figure, about 47k
instructions per tick, is an estimate from about 1300 profile samples of the
streamed tick (goal `streamed-tick-time-regression`).

## Scope

1. **Look for the copy first.** Disassemble the release `SimBenchmark` around
   the reads of `CreatureTick.advance`, in both the cave and the streamed
   specialisations, looking for a copy and destroy of `Simulation`. If there is
   clearly none, record the evidence and close the goal with no source change.
2. **Fix it where it exists**, or where the disassembly cannot tell. Read sites
   in `Sources/SimulationCore/Session/CreatureTick.swift`: the local
   `materialAt` (passed to pathing, `Creature.advance`, the charge dash and
   minion placement), the `acceptsWrite(at:in: simulation)` calls (digs, shots,
   blasts, remains) and the `material(at:in: simulation)` read for remains.
   Suggested shape: small non-mutating `Simulation` helpers that take the
   `CreatureCells` accessor and are called as methods on `simulation`, so the
   value is borrowed. The disassembly must show that the copy is gone.
3. **Measure base against fix**, two release builds, at least three alternating
   rounds of base, fix and base again as the control:
   - streamed: `SimBenchmark --streaming`, `WINDOW_INSTRUCTIONS` per tick and
     P50, with `TICKS_WITH_CREATURES`;
   - cave: `SimBenchmark --phased`, one-worker rows `idle_cave` and
     `cave_run_512x256`, difference of `INSTRUCTIONS` divided by the measured
     ticks (the figure covers the whole process, so only the difference means
     anything). Confirm with a temporary, uncommitted print that these scenes
     hold live creatures; without creatures a zero difference proves nothing.
4. **Keep the fix only if it is material:** the median saving on at least one of
   the three scenes is at least 25,000 instructions per tick and more than
   twice the control difference. Otherwise drop the source change and record
   the numbers.

Constraints: no behaviour change. Nothing inside `advance` writes cells or
changes residency today (digs, remains and blasts are queued for the next
tick), so keep reads live: no copy of the `Simulation` or of the cells taken
before the creature loop.

Non-goals: splitting or speeding up the rest of the creature pass and the other
`runLogic` reads in `CaveRun.swift` (goal `cave-run-logic-cost`), allocations,
a wider chunk-table interface, and new committed benchmark modes. No showcase
scenario (performance only).

## Acceptance

- The Result says what the disassembly showed for both specialisations.
- Unless the disassembly showed no copy, the Result states the instructions per
  tick of base, fix and control for the streamed scene and both cave scenes,
  whether each cave scene held live creatures, and which side of the 25,000
  threshold the saving fell on.
- If a fix is delivered, the disassembly of the fixed build shows no copy of
  `Simulation` at these reads; if not delivered, `git diff` against `main`
  shows no change under `Sources/`.
- `SimBenchmark --digest` and the `--phased` `DIGEST` values equal those of the
  base build, no replay golden or scenario fingerprint is re-recorded, and the
  existing creature, pathfinding, faction and pack-alert tests pass unedited.
