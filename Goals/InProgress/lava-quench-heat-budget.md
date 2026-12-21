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

Final values and rule:

- `quenchHeatCost` = 3000 = `initialHeat` (30000) / `quenchesPerFreshCell` (10), so a fresh lava cell boils 10 water cells. It is the goal's "about 10", kept after watching the demo; it is a tuning knob, not a measured optimum.
- Each processed lava turn with a cardinal water neighbour (checked down, left, right, up) boils the first one into steam (heat 200) and spends 3000 heat. At heat <= 3000 (including 0) it hardens to solid with zero thermal, exactly the old action, so lava with heat H boils max(1, ceil(H/3000)) cells. Lava that never touches water is unchanged (LavaFlowTests unmodified). `SaveCodec.rulesVersion` 31 -> 32; no NRSW/StreamedRunCodec bump. Docs: `docs/interfaces/materials-reactions.md`, `docs/interfaces/save-format.md`, `PLAN.md`.

Deviation from Scope item 1: on a turn where lava boils water it does not flow, ignite or cool (early return, mirroring FireBehavior), so lava falling past a side water column pauses up to 10 ticks while boiling. Also: ceil(H/cost) holds for quench contacts only; fire lava starts and flammables it heats can steam water on other turns, so an open scene boils more than the lava's own count.

Showcase (`lava-meets-water`):

- Now one 3x3 drop at (62,58,3,3); `durationTicks` 485 = last event tick 455 + 30 tick tail.
- Measured: first steam tick 36, first lava hardens 63, last lava hardens 285, last steam gone 454, peak steam 97 cells, peak basin water deficit 133 at tick 304, 9 cells of stone.
- MP4: /Users/nora/Noirpx-worktrees/lava-quench-heat-budget/.goal/showcase/lava-meets-water.mp4 (243 frames at 30 fps, rendered with `scripts/showcase-videos.sh` after the implementation commit; frames in the same folder as `final.frame-NNN.png`, frame N = tick 2N).
- The orange area around the falling lava in the frames is fire (the existing rule that lava ignites empty neighbours; measured 20 to 170 fire cells around 9 lava cells), not extra lava; lit and unlit orange counts are identical so it is not a lighting halo. Lava cells: 9 at ticks 2-60, 7 at 100, 4 at 200, 0 at 300.

Large-pour caveat:

- The old demo (23 drops of the same rect) no longer hardens: 205 of 207 lava cells are still molten at tick 600 and only about 42 water cells boil in total, a molten lid over the water. The cause (a steam cushion cutting lava off from water) is an untested hypothesis. The demo was cut to one drop; `LavaMeetsWaterPourTests.testLargePourLeavesMoltenLavaOverTheWater` pins the behaviour.
- Follow-up goal to file (priority 5 or higher): "lava over a steam cushion over water"; acceptance should name the 23-drop pour (lava ends in contact with the water and keeps boiling it until most of it has hardened); it likely touches how steam and lava swap places, which needs the owner's approval as in scope.

Consumers:

- Re-recorded digest pins (the non-quench path is unchanged, so any moved digest comes from a quench turn): SanctuarySaveFixtureTests (byte count 902636 -> 902658, byte hash, session digest), CreatureRelationsSaveTests pre-change fixture, GoldenDigests seed-42 phased, SimBenchmarkAllocationRunTests phased-1/4, SnapshotDigestPinTests.cavePhasedPins. Audio contact cup helpers now use lava at heat = `quenchHeatCost`.
- Unchanged: CreatureRelationsSaveTests seed 42, BiomeRegistryTests, CreatureFactionCombatTests, streamedPins, CaveSpawnReplayTests seeds 1 and 64.
- The only fingerprint that moved is lava-meets-water (339662ff21ec43d9 -> 8c44ea1d7f1f1104).

Checks: tester PASS, 173 focused tests; `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` exit 0 (4195 XCTest, 65 swift-testing, warnings 0); three code reviews APPROVE; merge-goal.sh runs the full checks.

Unverified: scene-by-scene confirmation that lava touches water in the five re-recorded pin scenes and how cave/streamed worlds with lava beside water now look (molten lids possible); the steam-cushion explanation; whether 3000 is the best cost; app build and launch (no app sources changed; only --quick before merge-goal.sh); MP4 duration measured only by frame count (ffprobe was blocked).
