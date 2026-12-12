---
id: world-streaming-biome-content
title: Stack the biome roster in the streamed world
status: inprogress
priority: 5
complexity: 7
track: noita
depends: [world-streaming, biome-roster-expansion, persistent-lava-budget-and-balance, streamed-showcase-capture]
blocked-by: []
areas: [worldgen, streaming]
runner: claude
---

## Why
The streamed world's generator has four fixed depth bands (rock with sand,
water and sand, ice and water, lava pockets): enough to measure streaming, not
enough to feel like distinct places, and unrelated to the eight biomes Cave Run
already has (`CaveBiomeRoster`: Mossy Surface, Collapsed Mine, Coal Works,
Flooded Galleries, Frozen Vault, Fungal Hollow, Ember Shafts, Crystal Lab).
PLAN.md ("Scale and performance") names per-band content as a gap of the
streamed world, and one continuous world per run (`world-continuous-descent`)
needs the roster stacked by depth. Serves PLAN.md pillar 4
(Descent and run structure: distinct biomes in a vertical descent).

## Scope
- `Sources/SimulationCore/World/StreamedWorldGenerator.swift`: the depth bands
  are the roster's biomes in roster order, one band per biome, each band's
  material palette taken from that biome's densities. The generator stays a
  pure, integer-only, position-keyed function of seed and cell with no seams at
  generation-chunk edges; roster values that are floating point are converted
  to integer thresholds once, in a table that a test checks against the roster.
  The guide corridor and one gallery per band stay navigable.
  `StreamedWorldGenerator.bandCount` and everything that reads it (starts,
  settings parsing, tests) follow the roster's biome count.
- A biome lookup by cell (`band(atX:depth:)` today) exposes the biome name, and
  the streamed `SnapshotBundle` publishes it in `biomeName` in place of the
  fixed "Streamed world", so the HUD names the biome the character is in.
- Each band's acting materials are sized against
  `StreamedWorld.maxActingCellsInSimulatedRegion` with the measured growth
  factors of `persistent-lava-budget-and-balance`; a material whose reactions
  grow acting cells gets its own factor from a measurement, not a guess.
- Streamed goldens are regenerated with `scripts/regenerate-golden-digests.sh`.
- Docs: `docs/interfaces/world-streaming.md` ("Generator", "Budget") and
  PLAN.md describe the biome bands.
- Non-goals: creatures (`world-streaming-creatures`), structure templates,
  hazards and blended transitions (`world-biome-variety` sub-goals), new
  materials, sanctuaries, any change to `CaveWorldGenerator` or Cave Run.

Assumption: the roster is read directly from `CaveBiomeRoster`; this goal does
not wait for `world-biome-registry`, whose registry can replace the lookup
later without changing generator output.

## Acceptance
- Seam, determinism and navigability tests (the pattern of
  `StreamedWorldGenerationTests`) loop over every band: a chunk generated alone
  equals the same chunk cut from a larger rectangle, two generators with one
  seed agree, the corridor and each band's gallery are walkable.
- A test asserts each band holds at least one material that no neighboring
  band holds, and that the band order equals the roster order.
- `StreamedWorldContentBudgetTests` has one case per band and passes;
  `SimBenchmark --streaming` and `--streaming-priority` pass their tick,
  residency and acting-cell limits.
- A host test starts `gallery:<band>` for the first and last band and gets
  that biome's name in the bundle.
- `scripts/replay-gate.sh` passes with the regenerated goldens, which the
  Result lists.
- Showcase: one scenario under `Sources/SandboxScenarios/Scenarios/` crosses a
  band boundary in the streamed world and shows two biomes' materials; a test
  asserts the crossing happens inside its `durationTicks`; the MP4 rendered
  with `CaptureComparison --scenario <id> --out .goal/showcase/<id>.mp4` is in
  the QA evidence by absolute path.
- One headless screenshot per band (`SimBenchmark --streaming --screenshots`).

## Result
The streamed world now stacks the eight Cave Run biomes by depth and the HUD
names the biome you are in. On screen the bands still look almost the same:
pocket materials are so sparse that no capture at a gallery start shows any, so
the name is what tells them apart. Thresholds follow the roster densities;
denser pockets need their own goal.

- Generator: `bandCount` is 8, each band has a pocket palette taken from the
  roster; `gallery:0` to `gallery:7` start in their band. The same seed now
  produces different streamed terrain.
- Budget: acting-cell peak 92 of 256 (margin 164, band 0); tick p95 443 us,
  749 us on the priority run; residency peak 268. Bands 1 and 6 are sampled only
  along the descent (14 and 6 generated cells), too few to trust their measured
  factor of 1, so they keep the inherited lava factor of 9.
- Showcase: new `streamed-band-boundary` (band 3 to 4, a pocket material from
  each comes into view); `streamed-lava-band` moved to band 6, seed 2.
- Streamed goldens changed (Cave Run unchanged): `StreamedRunReplayTests`
  `0x94bafd378f76263e` to `0xa904b2ed878a363a`,
  `StreamedWorldPriorityReplayTests` `0x7f7eb5d6eb1e4649` to
  `0x2100535f844e77ef`, `StreamedWorldReplayTests` `0xf2e2db759e8d1de8` to
  `0xd8daadfde5e90e14`. Fingerprints: `streamed-lava-band`,
  `guide-corridor-descent`, `streamed-band-boundary` (new).
- Checks: replay and phased replay gates pass; `checks.sh --quick` passed (2673
  tests) before one fast test was added, which passed in focused runs; hosted
  `AppleHostTests` 44 passed; the macOS app launched muted. The slow tier runs
  only in delivery.
- Unverified: the slow tier was denied during development; nobody watched the
  showcase videos, and the lava one is under one second long; walking is
  exercised in band 0 only (band 7, where magic liquid eats rock walls, is
  untested); growth over a long dwell and iPhone performance are unmeasured.
- Follow-up: `streamed-band-pocket-density`. `streamed-band2-reaction-factor` is
  obsolete (band 2 is now Coal Works, factor 1); drop recommended.
  `streamed-lava-dwell-growth` should now name bands 1, 6 and 7.
