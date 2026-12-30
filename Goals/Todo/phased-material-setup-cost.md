---
id: phased-material-setup-cost
title: Attribute and shrink the phased material pass setup
status: todo
priority: 40
complexity: 5
epic: performance
depends: [phased-benchmark-ab-comparison]
blocked-by: []
areas: [sim-engine]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

PLAN.md, "Serial share of a phased tick": the `materialSetup` row takes 18.7% of
the P50 tick on `cave_run_512x256` (297 us over four phases, 17.9 to 19.6% over
three runs on a loaded Mac) and 9.5% on `idle_cave`, but at most 1.8% on the
dense scenes. It is serial work, so it limits how large a world can be as cores
are added. Which part of the row costs the time is unknown.

## Scope

The row is the setup in `advancePhasedMaterialPass`
(`Sources/SimulationCore/Session/Simulation.swift`, "Phased material pass"):
gathering and sorting the source chunks, `table.begin` and
`table.addExisting(writable: true)` once per tick, then before each of the four
phases `buildPhasedUnits` and `table.resolveNeighbourhoods()`
(`PhasedChunkTable.swift`). A writable add copies any array that a snapshot
still shares.

First, split the row:

- Add `TickPass` cases (`Session/TickPass.swift`): `materialSources` (gather,
  sort, begin and the source adds, array copies included) and
  `materialNeighbourhoods`. `materialSetup` keeps the unit building, with the
  adds that unit building makes. `TickPassHookTests` and README.md follow.
- Record the three rows with `SimBenchmark --tick-passes` on all five scenes
  (instructions and wall time).

Then make the largest of the three cheaper, single-threaded. The order of
chunk entries and units stays as today.

Keep rule, measured with `scripts/compare-simbenchmark.py` against the commit
that has the split but not the change:

- Keep the change only when the summed median instructions of the three rows on
  `cave_run_512x256` fall by at least 10%, the fall is more than the control's
  deviation, and no `--phased` instruction row fails. An `undecidable` row is
  measured again with more rounds; it does not count as a pass.
- Otherwise revert the change. The goal then ends with the split, the measured
  figures and the reason.

Running setup on the workers is not part of this goal: it needs its own
determinism work and may not pay for its dispatch. If the three rows still sum
to 15% or more of the P50 tick on a cave scene afterwards, add a goal file in
`Goals/Planning/` for it with the figures.

Out of scope: tile size, phase count, rules, what the workers do, the streamed
world's residency, and the allocation work of `sim-scratch-buffers` and its
follow-ups.

## Acceptance

- [ ] `--tick-passes` reports `materialSources`, `materialSetup` and
      `materialNeighbourhoods`, and `TickPassHookTests` covers the new order.
- [ ] `## Result` lists each of the three rows on all five scenes (P50, share,
      instructions) before and after, with the load averages of the runs.
- [ ] `## Result` shows the comparison for the keep rule and says whether the
      change is kept, or why nothing was worth changing.
- [ ] `SimBenchmark --digest` output equals `main`'s, and phased digests are
      equal on 1, 2 and 4 workers.
- [ ] `scripts/phased-replay-gate.sh` and `scripts/replay-gate.sh` pass with no
      golden re-recorded.
- [ ] PLAN.md "Serial share of a phased tick" records the split rows and the
      outcome.
