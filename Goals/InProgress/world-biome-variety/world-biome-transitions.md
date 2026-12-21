---
id: world-biome-transitions
title: Blended biome transitions at band boundaries
status: inprogress
priority: 44
complexity: 6
track: noita
depends: [world-biome-registry]
blocked-by: []
areas: [worldgen]
runner: claude
group: world-biome-variety
---

## Why

Current `transitionRows` (1 or 2) only interpolates carve threshold/frequency and density multipliers. Structural motifs and hazards should also blend across band boundaries so biome changes feel gradual, not abrupt. Noita's biome boundaries show gradual structural and hazard shifts over several screens.

## Scope

Extend `CaveWorldGenerator` interpolation logic for transition rows:

- Structure passes: blend motif probabilities in transition rows (e.g., 50% pillarField + 50% bridgeSpan from adjacent biomes)
- Hazard passes: allow both biomes' hazards at reduced density in transition rows
- Add transition-specific motifs: `iceToStonePillar`, `lavaToWaterFall`, `fungalToStoneWall` (data-driven via registry)
- Transition logic uses existing `transitionRows` (1 or 2) from `CaveBiomeConfig`
- Blend band of 128 cells (configurable); reconcile it with `transitionRows`, reshaping the interpolation if rows cannot express it
- Material densities interpolate across the band (about 50/50 at the middle)
- Creature spawn tables mix: upper creatures fade out, lower ones fade in
- Hazards of both biomes run at reduced rate inside the band
- Ambient light and color interpolate between the two biomes' registry values

Out of scope: audio crossfade (audio goals), material reaction blending (belongs to `biome-material-behaviors`), continuous-descent stitching (belongs to `world-continuous-descent`).

## Acceptance

- [ ] Visual inspection: band boundaries show gradual structural/hazard change over the blend band
- [ ] No hard cutoff: pillars don't stop exactly at band edge; gas pockets thin out
- [ ] Transition-specific motifs appear only in transition rows
- [ ] Deterministic: same seed = identical transition cells
- [ ] Regression test: transition row material/structure counts match golden masters
- [ ] `swift test --parallel -c release` passes; transition blend tests added
- [ ] Unit tests: material densities at the top, middle and bottom of the band, and creature spawn weights across it
- [ ] A `BiomeTransition` showcase scenario descends through a band and shows mixed materials, creatures and light

## Result

Delivered: the streamed-world blend only.

- A 128-row blend zone (64 rows either side of each column's band boundary;
  fixed width, not configurable) mixes terrain pockets and creature rosters.
  Pockets come from a noise-displaced owner with a rock owner seam, so pockets
  of different bands are never adjacent; the pocket threshold is the owner
  band's `pocketAbove`. Creature rosters mix by weight, using bits 16-23 of the
  existing anchor draw, so no new RNG draw is added.
- Terrain version is 3. The codec refuses version-2 streamed saves on purpose;
  there is no migration.
- Cells and creature plans outside the zones are byte-identical to before, pinned
  by tests. The 5 golden digests are unchanged; Cave Run is untouched.
- `Tests/ScenarioFingerprints/streamed-sanctuary-crossing.txt` moved
  `b8967858dc87345d` to `3ac9130c32ce5666` because its route crosses a zone
  (intended). `streamed-biome-transition.txt` is new.

Showcase: scenario `streamed-biome-transition`, MP4
`/Users/nora/Noirpx-worktrees/world-biome-transitions/.goal/showcase/streamed-biome-transition.mp4`
(the worktree is pruned after merge; the scenario renders with
`scripts/showcase-videos.sh`). It uses seed 20581 (seed 1 never shows zone
pockets at the corridor) and start depth 16700. `durationTicks` is 178: zone
entry at tick 22, zone exit at tick 170, plus 8. The frames show Flooded
Galleries, Sanctuary and Frozen Vault with specks of both palettes. The effect
is subtle (tens of pocket cells per view) and no creature is visible in the
frames, so creature mixing is proven by unit tests only.

Evidence:

- Code review APPROVE; tester PASS.
- Focused filter: 115 cases, 0 failures.
- `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` exit 0: xctest
  4263 passed and 49 skipped, swift-testing 65 passed, 3 builds, 0 warnings,
  replay gate 5 digests match.
- Zone acting-cell maximum 382 against a limit of 2496.
- `SimBenchmark --streaming` P95 about 62-69 us after against about 140 us
  before, measured on a loaded machine: it shows no slowdown only and is not
  iPhone evidence.

Not met in this slice (owner-sanctioned narrowing), with the owning goal:

- Visible gradual structural and hazard change, pillar and gas thinning, Cave
  Run `transitionRows` blending, and the Cave Run transition motifs
  (`iceToStonePillar`, `lavaToWaterFall`, `fungalToStoneWall`):
  `cave-run-biome-blend-structures`.
- Transition motifs in streamed runs: `streamed-biome-transition-motifs`.
- Ambient light and colour: `streamed-biome-ambient-light`.
- `BackgroundPattern` tint: `world-background-biome-blend` (existing).
- "Transition row counts match golden masters" is replaced by the pinned
  outside-zone tests and the share-rises tests.
- The showcase's "mixed materials, creatures and light" shows pockets of both
  bands and a biome label change only.

Unverified:

- No muted app launch and no iOS device build: no UI or host files changed, and
  goalq reports visual-required as not required.
- `StreamedWorldSlowTests` ran once (4 passed).
- On-device performance and look on an iPhone.
- Whether a player notices the blend in normal play.
- The showcase depends on one seed and the fall path.
- `--full` checks are run by `merge-goal.sh`.

Residuals:

- Caves, carved paths and rooms still follow the hard band edge.
- The comment "the band seam" at
  `Tests/SimulationCoreTests/StreamedWorldBlendTests.swift:346` is stale; it is
  folded into `cave-run-biome-blend-structures`.
- Pocket sparsity limits visibility; see `streamed-band-pocket-density`.
- A future showcase should pick its seed through a test rather than by hand.
