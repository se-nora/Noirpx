---
id: lava-quench-heat-budget
title: Lava spends its heat boiling water instead of hardening on first contact
status: inprogress
priority: 5
complexity: 4
runner: claude
track: noita
depends: []
blocked-by: []
areas: [sim-rules]
---

## Why

In the "Lava meets water" demo lava goes solid almost at once. Cause:
`LavaBehavior.resolve` (`Sources/SimulationCore/Materials/LavaBehavior.swift`)
checks the four cardinal neighbours for water before anything else. On a hit it
writes the lava cell to `.solid`, one water cell to `.steam` (heat
`quenchSteamHeat` = 200) and zeroes the lava's thermal state, then returns
before the cooling code runs. The lava's heat (seeded at 30000, about 120000
turns of natural cooling) is never read, so one lava cell always boils exactly
one water cell and hardens on its next processed turn, however hot it is. Lava
is meant to be very hot; it should boil a lot of water before it cools to
stone. Nora asked for this on 2026-12-21 ("it should have a much higher heat to
evaporate the water").

## Scope

Make the quench spend heat from the lava cell's own thermal state, so lava
boils several water cells before it hardens.

1. In `LavaBehavior.resolve`, a lava cell that touches water boils one adjacent
   water cell (same neighbour order as today) and loses `quenchHeatCost` heat.
   The lava cell stays lava, keeps its remaining heat, and keeps flowing,
   igniting and cooling by the existing rules. When the remaining heat would
   reach 0 (heat <= `quenchHeatCost`), it hardens to `.solid` and boils that
   last water cell, as today.
2. `quenchHeatCost` is a named constant next to `quenchSteamHeat`. Starting
   value 3000, so a fresh lava cell (30000) boils about 10 water cells. This
   number is Nora's "about 10" assumption and a tuning knob: pick it by what the
   demo looks like, state the final value and the reasoning in `## Result`, and
   keep the relation to `initialHeat` visible (derive it, for example
   `initialHeat / quenchesPerFreshCell`, rather than a second magic number).
3. Boiled water still gets steam with heat `quenchSteamHeat`; the lava + water
   contact event (material `lava`, secondary `water`, position the water cell,
   intensity 200) is still emitted once per boiled cell. A lava cell that is
   already stone-bound this turn behaves exactly as before.
4. Bump `SaveCodec.rulesVersion` (31 to 32), per the existing convention for a
   rule change, and keep the save round-trip tests green.
5. Update `docs/interfaces/materials-reactions.md`: the `lava` entry
   ("Water adjacency converts lava to solid...") and the contact table, as
   present-tense blueprint text, no change history.
6. Check every other consumer of lava-meets-water behaviour and re-record what
   moves intentionally: scenarios using lava near water, streamed and cave
   worlds with lava next to water, `Tests/ScenarioFingerprints/`, creature and
   hazard tests that assume instant hardening. Grep, do not trust memory.

Out of scope: lava sinking into or displacing water, new materials, changing
`initialHeat` or the 1-per-4-turns natural cooling, the steam and condensation
rules, damage values.

## Acceptance

- A lava cell with heat H surrounded by water boils exactly
  `ceil(H / quenchHeatCost)` water cells before it becomes `.solid` (test with a
  fresh 30000 cell and with a low-heat cell; a heat-1 lava cell next to water
  still hardens at once while boiling one cell).
- Lava that has not touched water behaves byte-identically to before (existing
  `LavaFlowTests` and streamed-lava tests green unmodified except where they
  assert instant hardening, which are updated and named for the new intent).
- Negative test: lava next to no water never loses heat to a quench; lava
  next to steam, ice or solid does not spend quench heat.
- Determinism: the same seed gives the same result across runs, phased and
  non-phased, and the save round-trips with the new `rulesVersion`.
- Showcase: update the `lava-meets-water` scenario
  (`Sources/SandboxScenarios/Scenarios/LavaMeetsWater.swift`): re-measure
  `durationTicks` and `durationRationale` from the new events (last lava
  hardens, last steam condenses), fix the title/summary/doc comment that still
  say lava hardens "where it meets water", and render
  `.build/release/CaptureComparison --scenario lava-meets-water --out
  .goal/showcase/lava-meets-water.mp4`. Open frames with `--frames` and say
  what they show: the pour should visibly boil much more water than it turns to
  stone. Put the absolute MP4 path in the QA evidence; re-record
  `Tests/ScenarioFingerprints` for every moved scenario.
- `scripts/checks.sh` full mode green; zero new warnings.

## Result
