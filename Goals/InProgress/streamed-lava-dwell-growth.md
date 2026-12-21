---
id: streamed-lava-dwell-growth
title: Charge the streamed liquid bands their growth under a long dwell
status: inprogress
priority: 45
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [worldgen, streaming]
runner: claude
---

## Why

The content budget keeps every simulated region within 3/4 of
`StreamedWorld.maxActingCellsInSimulatedRegion` (192 of 256 acting cells), after
multiplying a band's generated acting cells by its charged reaction factor
(`StreamedWorldContentBudgetTests`). The factors come from `SimBenchmark
--streaming`, where the camera keeps moving; `docs/interfaces/world-streaming.md`
("Dwell is not measured") names the gap. Lava stays molten for a whole run (it
cools over about 120,000 processed turns) and sets fire to every empty
neighbour, and Crystal Lab's magic liquid turns its own rock walls into acting
products. A player who stops in a pocket of band 1 (Collapsed Mine), band 6
(Ember Shafts) or band 7 (Crystal Lab) can therefore see more acting cells than
the path measured, and the lava bands carry an inherited floor of 9 backed by a
weak path sample (generated peaks 14 and 6). Serves PLAN.md pillar 7 (scale and
performance): the region budget has to hold for a player who stands still, not
only one who moves.

## Scope

- `Sources/SimBenchmark/StreamingGrowth.swift` and `StreamingBenchmark.swift`: a
  dwell probe in `SimBenchmark --streaming`. For each band, a stationary focus
  at the band's pocket region (the `StreamedRun.Start.gallery(band:)` start is
  the reference position), a declared dwell length in ticks, and one line per
  band such as `STREAMING_DWELL BAND=.. FOCUS=.. DWELL_TICKS=.. GENERATED=..
  LIVE_PEAK=.. LIVE_END=.. RATIO=.. FACTOR=..`. The run fails when a band has no
  generated acting cell or the dwell peak exceeds the acting-cell budget.
- `Tests/SimulationCoreTests/StreamedWorldContentBudgetTests.swift`: a band
  whose generated peak still fits the budget at its dwell factor is charged the
  larger of its path factor and its dwell factor (bands 1, 6 and 7 are the
  expected movers; every band is measured so none is assumed).
- A band that fails the budget at its dwell factor keeps its present charged
  factor. This goal changes neither the generator, the material rules nor the
  budget for it: the doc table states the shortfall, and the delivery files one
  Planning goal that names the band, the measured dwell peak and the three
  candidate fixes (thinner pockets, a rule change, a larger budget) for the
  owner to choose from.
- `docs/interfaces/world-streaming.md`: the factor table gains the dwell column
  and the "Dwell is not measured" sentence becomes the measurement.
- Non-goals: material rules, `CaveBiomeRoster`, Cave Run, the pocket density
  work (`streamed-band-pocket-density` follows this goal), the acting budget
  itself.

## Acceptance

The acceptance holds whatever the dwell measurement turns out to be.

- `SimBenchmark --streaming` prints one `STREAMING_DWELL` line per band with the
  dwell length in ticks, the generated count of the same region and the live
  peak; the existing `STREAMING_GROWTH` lines and the run's exit status keep
  their meaning.
- `StreamedWorldContentBudgetTests` passes in release with every charged factor
  at or above the path factor, and at or above the dwell factor printed by that
  run for every band that fits the budget at it.
- For each band that does not fit the budget at its dwell factor, the doc table
  states the shortfall and a Planning goal with the measurement and the three
  candidate fixes exists; the Result names it. If every band fits, the Result
  says so.
- The streaming doc's factor table states both measurements per band.
- No golden and no fingerprint changes (the generator is not edited).
- `scripts/replay-gate.sh` and `scripts/phased-replay-gate.sh` pass.

## Result

`SimBenchmark --streaming` now holds the camera still in each band for 3,600
ticks and prints one `STREAMING_DWELL` line per band, between the
`STREAMING_GROWTH` lines and `STREAMING_RESULT`. Each band gets a fresh world,
and the focus is the densest of 28 fixed whole-window positions (the gallery
start plus 576-cell shifts of -15...12, ties to the nearer shift). No creatures
step. A band with no generated acting cell, a region that is not a full 9 x 9
inside the band, or fewer than 3,600 ticks fails `DWELL_UNMEASURED`; a live
peak above 3,328 fails `DWELL_ACTING_CEILING`. The dwell runs last, so the path
figures and `RSS_END` are unchanged (growth lines byte-identical to the base).

Measured dwell factors for bands 0..7: 1, 1, 1, 1, 1, 1, 1, 3. Only band 7
(Crystal Lab) grows when the camera stays: 49 generated acting cells peak at
108 on tick 3 (ratio 2.205, factor 3) and decay to 32. Lava bands 1 and 6 show
no growth in their densest window (factor 1), so they keep their inherited
floor of 9. Charged factors are 1, 9, 1, 1, 1, 1, 9, 3; only band 7 moves (2 to
3).

**Every band fits the budget at its dwell factor** (largest sampled maximum
times dwell factor is 105 against the limit of 2,496), so no Planning goal is
filed. The goal text's "192 of 256" is stale; the live budget is 2,496 of
3,328.

Evidence: two `--streaming` runs give byte-identical dwell lines; a 36,000-tick
trial gave identical peaks and factors for every band, so 3,600 ticks ships;
the slow test `testFullDescentMeetsCeilingsAndTickBudget` passes (7.3 s wall);
42 focused tests pass in release; `scripts/replay-gate.sh` and
`scripts/phased-replay-gate.sh` pass; `NOIRPX_WARNING_GATE=1 scripts/checks.sh
--quick` passes with no new warning. Nothing under `Sources/SimulationCore`,
goldens or `Tests/ScenarioFingerprints` changed.

Not verified: the dwell factor is the ratio of the densest of 28 fixed windows
per band, not a bound over every pocket; creatures are not stepped during the
dwell; worker independence is pinned over 8 ticks at band 7 (the full run is
repeatable at WORKERS=2 only). The `dwellFactor` constants in the budget test
are hand-copied from the probe, and nothing links them to it. The dwell probe
adds about 10 s CPU to `--streaming` (measured under machine load). Lava
bands 1 and 6 stay exactly at their generated count (14 and 16) for 3,600 and
for 36,000 ticks; why they do not grow (sealed pockets, asleep cells, or
non-lava acting cells) is not established, so their floor of 9 is still not
backed by a measurement. Follow-up input for `streamed-band-pocket-density`:
measure a lava pocket the player has opened. The slow-test wall time stayed flat
(7.8 s before, 7.3 s after) although the standalone run adds CPU; load
difference is suspected, not confirmed, and `merge-goal.sh --checks full` runs
the slow tier.

QA skipped: no ui/render/host area, no AppleHost, Xcode project,
`GamePresentation` or `.metal` path in the diff, and the reviewer's APPROVE and
the tester's PASS cover every criterion with command results. Showcase scenario:
exempt, a measurement and documentation change with no visible behavior.
Visual check: not required (`goalq visual-required`: no qa area or path).
