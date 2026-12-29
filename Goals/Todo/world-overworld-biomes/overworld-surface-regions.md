---
id: overworld-surface-regions
title: Split the surface into three regions with their own ground and hazard
status: todo
priority: 48
complexity: 8
track: noita
depends: [world-surface-opening, boss-arena-daily-seeds]
blocked-by: []
areas: [worldgen, streaming]
runner: claude
group: world-overworld-biomes
---

## Why

The surface from `world-surface-opening` is the same everywhere, so walking sideways leads to nothing new. Three
regions make the direction a choice: a mild one at the start and a different danger on each side.

## Scope

- New file `Sources/SimulationCore/World/StreamedSurfaceRegion.swift`: the region enum, one table row per region
  (name, height shape, ground material, hazard) and a pure function from seed and column to region.
- Layout: the start region covers the columns within 768 of the start column. The two others fill the rest, one on each
  side. A bit of the seed decides which is left. Why: both are under two screens away, and seeds still differ.
- Regions:
  - Moss Downs (start): low rolling hills, ground `solid`, shallow `water` pools. Harmless.
  - Cinder Barrens: steep jagged ridges, ground `volcanicRock`, small `lava` basins.
  - Brine Flats: flat ground cut by pits, ground `sandstone`, `acid` at the bottom of some pits.
- `surfaceDepth(atX:)` takes its shape from the region. Over 256 columns around each region border, height is
  interpolated between both shapes and seeded noise picks each cell's ground material. The height has no jump there.
- The ground material replaces `solid` cells in the first 64 rows below the surface. Caverns, the corridor and band 0's
  pockets keep their rules. Use only ground materials that do not act. Why: `topsoil` and `sand` act every tick, and a
  whole surface of them would exceed the acting-cell budget.
- Basins: the surface is cut into world-aligned tiles of 256 columns, each with at most one hashed basin of at most 40 x
  6 liquid cells. A basin is filled level, is closed by rock at the bottom and both sides, stays inside its tile and
  its region, and is at least 128 columns from the start and clear of the corridor mouth and caverns by
  `pocketClearance`.
- One tile per region always has its basin, with no hashed chance: in Moss Downs the first whole tile on the side
  of the lower column numbers that ends at least 256 columns from the start column, in each side region the first whole
  tile that starts at least 1,152 columns outward from the region border. Why there: `overworld-surface-landmarks` uses the
  other side of the start and the first 1,024 columns of a side region, and the place does not depend on how far a region
  reaches. There the generator levels the surface under
  the basin and fills caverns within `pocketClearance` of it with rock, so the rules above always hold. Why: Moss Downs has
  only about six tiles, too few to rely on chance.
- Acid eats `solid` and `sandstone`, so an acid basin is lined with two cells of `glass`, which is acid-proof.
- Everything stays crossable: no slope or pit wall is higher than the player can climb by jumping and levitating on one
  charge of energy, and no pit is deeper than 48 rows. Falls over `PlayerVitals.safeFallCells` may hurt outside Moss
  Downs, never inside it.
- `StreamedWorldContentBudgetTests` covers the surface rows with basins counted. Take the growth factor for lava and
  acid basins from `SimBenchmark --streaming`, as the band factors in that test are. If the budget is exceeded, make the basins smaller.
- `biomeName(at:)` gives the region's name from the open air down to 64 rows below the surface, so the HUD shows it.
  `band(at:)` and the background, which is chosen by band, do not change.
- `StreamedRun.Start` gets a case for standing on the surface at a given column, for tests, headless states and
  scenarios. The normal start does not change.
- `terrainVersion` goes up by one, fingerprints are re-pinned, older streamed saves are refused.
- One time-boxed streamed showcase scenario that walks across a region border and shows a hazard basin. A headless
  state for each of the two side regions (`scripts/headless-states/`, `docs/game-states.md`). Update
  `docs/interfaces/world-streaming.md` and `docs/interfaces/save-format.md`.
- Non-goals: surface creatures, landmarks, more regions, a sky or light per region, weather, new materials, changes
  below 64 rows under the surface, Cave Run.

## Acceptance

Committed tests cover only the five daily seeds (`DailyWorld.seeds`), because generating worlds is slow; trying more
seeds while developing is fine. The daily seeds change every day, so every region gets its basin by construction (the
fixed basin tile above), not by luck. A seed that fails shows a defect in the generator or in what the test assumes:
fix that, never pin or swap a seed.

- [ ] Every daily seed has all three regions. The start is in Moss Downs. The two values of the side
  bit give the two side orders (tested on the region function alone, without generating a world).
- [ ] The three height shapes differ measurably: a test compares steepness and height range per region and names the
  limits.
- [ ] Neighbouring columns at a region border differ in height by no more than the steeper region allows inside itself.
- [ ] Each region holds its ground material and at least one basin of its hazard. No basin holds another region's
  hazard, and none is within 128 columns of the start.
- [ ] An untouched basin keeps all its liquid and its rock for 600 ticks, with one worker and with several, and the digests agree.
- [ ] A simulated character crosses from the start 512 columns into each side region by walking, jumping and
  levitating, on every daily seed. Hazard damage is switched off or avoided for this test.
- [ ] Lava and acid basins hurt the character by the existing contact rules, and a death there gives the usual death
  screen state.
- [ ] `material(at:)` equals `materials(in:)` over rectangles across the surface, region borders and chunk edges, and two
  chunk load orders give identical cells.
- [ ] Cells more than 64 rows below the surface are unchanged.
- [ ] The HUD names the region on the surface and the band's biome below it.
- [ ] Save and restore on the surface keep dug ground and drained basins. A save with the previous `terrainVersion` is
  refused with the existing error. Cave Run is unchanged.
- [ ] The acting-cell budget test and the streaming benchmark stay within their limits.
- [ ] Stills of the three regions and the showcase MP4 are opened and described.

## Result
