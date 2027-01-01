# World streaming

`StreamedWorld` is a finite 16,384 × 32,768-cell world (536,870,912 cells,
about 61% of Noita's base map) whose terrain comes from a stateless generator
and whose cells exist in memory only inside a bounded window around a focus
cell. Chunks near the focus are generated first and simulated; far chunks are
not simulated, and far chunks nobody wrote to are dropped and regenerate on
return. It lives in `SimulationCore` (`Session/StreamedWorld.swift`) and is
driven headless by `SimBenchmark --streaming` and
`SimBenchmark --streaming-priority`, and in the app by the opt-in
`StreamedRun` session (see [Streamed run in the app](#streamed-run-in-the-app)).

The design follows the shape of Noita's streaming in PLAN.md (512 × 512
generation chunks loaded around the camera, about a dozen resident, 64 × 64
simulation chunks with dirty rects) and adapts it in three ways: generation
is a pure per-cell integer function, so generation chunks cannot have seams;
installs happen per 64 × 64 simulation chunk under a per-tick cap, which
bounds spikes; and only chunks with external writes persist.

## Geometry

- Cells: x 0...16,383, y -32,768...-1 (`StreamedWorld.worldCells`). y points
  up, so the top row is y = -1 and depth = -1 - y.
- Simulation chunks: 256 × 512 = 131,072 chunks, x 0...255, y -512...-1
  (`worldChunks`). Generation chunks are 512 × 512 cells (8 × 8 simulation
  chunks), gx 0...31 and gy -64...-1.
- The 8 outermost cells on every side are rock. World edges lie on chunk
  edges, and every chunk window is clipped to the world.
- Negative coordinates use floor division throughout (`SimulationGrid.locate`,
  arithmetic shifts), so chunk and lattice indices are exact on every row.

## Generator

`StreamedWorldGenerator(seed:)` is a pure function of (seed, cell): no
mutable state, caches between calls, neighbor reads or visit order. All
arithmetic is integer: hashed value noise on power-of-two lattices with a
fixed-point smoothstep and integer interpolation, so a cell is identical on
every platform and build, and any rectangle equals the union of its cells.
`material(at:)` is the per-cell reference; `materials(in:)` evaluates a
rectangle with shared lattice values and is bit-equal to it;
`simulationChunkContent(at:)` returns one 64 × 64 chunk with each cell in its
start state at the ambient temperature of its tile and zero motion.

`StreamedWorldGenerator.terrainVersion` (8) names the terrain this output
belongs to. `StreamedWorldGeneratorFingerprintTests` pins an FNV-1a
fingerprint over every plane (materials, thermal states, velocities,
remainders) of ten sampled chunks for three seeds next to it: any change to
`simulationChunkContent(at:)` output bumps the version and re-pins the
fingerprints in the same change.

Layers, in priority order per cell:

1. **Border:** rock within 8 cells of any world edge.
2. **Sanctuary rooms:** inside a room's `outer` rectangle, `.sanctuaryWall`
   shell cells and empty interior and opening cells (see
   [Sanctuary rooms](#sanctuary-rooms)).
3. **Carved paths (empty):** a 97 × 64 spawn room at the top; a 25-cell-wide
   guide corridor from depth 8 to the bottom, meandering ±640 cells around
   x = 8,192 (`corridorCenterX(atY:)`, at most about 0.94 cells per row, so a
   7 × 16 character always fits); and one 25-cell-tall gallery across the full
   interior width in each band (`galleryCenterY(band:atX:)`, which returns a
   cell y).
4. **Spawn pad:** rock in `spawnPad`, one row as wide as the character
   (`FixtureCharacter.width`) directly under the spawn room (y = -73), so she
   starts on solid ground in every world. `init(seed:)` plans it once: among
   the positions under the room and beside the guide corridor, the one that
   adds the fewest cells to the terrain, then the nearest to the room's center,
   then the leftmost. A world with a clear stretch of floor there gains no
   cell; in the others the pad completes a ledge or is a free slab. The
   corridor stays open beside it.
5. **Depth bands:** eight bands (`bandCount`, one per `CaveBiomeRoster`
   biome), 4,096 rows apart. Band b is the biome of roster level b + 1. The
   boundary between bands k - 1 and k lies at depth 4,096k + 64 to
   4,096k + 448, wobbling ±192 cells with the column, and is the middle of a
   128-row blend zone (below).
6. **Caverns:** a cell is open where its density falls below the band's
   threshold (29,500 in every band). Density weighs three noise octaves 2:4:2
   (lattices 256 × 128, 64 × 32 and 16 × 8 cells); the medium octave carries
   half the weight, so every 512 × 512 generation chunk keeps an open fraction
   near the band's average instead of swinging with the coarse caverns alone.
7. **Pockets:** rock more than 24 cells from every carved path and outside
   every room's `outer` grown by 24 cells (`pocketClearance`) takes one of
   its owner band's two palette materials where pocket noise (lattices 32 × 8
   and 8 × 4 cells) is above the owner band's `pocketAbove` threshold. A
   cell's owner is its band, or inside a blend zone the band its owner noise
   picks. Two seams keep rock between materials (below).
8. Rock otherwise.

The gallery of band b is centred at depth 4,096b + 2,304, meandering ±640
cells with the column, so it lies at least 1,200 rows inside its band.

| Band | Biome | Depth at every column | Primary (score) | Secondary (score) | `primaryBelow` | `pocketAbove` |
| --- | --- | --- | --- | --- | --- | --- |
| 0 | Mossy Surface | 8 to 4,159 | slime (550) | ice (450) | 36,044 | 58,000 |
| 1 | Collapsed Mine | 4,544 to 8,255 | lava (470) | pitch (400) | 35,404 | 61,500 |
| 2 | Coal Works | 8,640 to 12,351 | pitch (700) | oil (620) | 34,753 | 58,925 |
| 3 | Flooded Galleries | 12,736 to 16,447 | water (950) | slime (570) | 40,960 | 58,925 |
| 4 | Frozen Vault | 16,832 to 20,543 | ice (1,000) | gold (550) | 42,281 | 58,925 |
| 5 | Fungal Hollow | 20,928 to 24,639 | slime (900) | blood (560) | 40,398 | 58,925 |
| 6 | Ember Shafts | 25,024 to 28,735 | lava (900) | gunpowder (480) | 42,740 | 60,750 |
| 7 | Crystal Lab | 29,120 to 32,759 | magic liquid (900) | acid (510) | 41,831 | 59,750 |

The depth column is `nominalDepths(band:)`: the rows that belong to the band
whatever the boundary wobble. Boundary k = 1...7 also holds sanctuary room k,
whose rows lie at depths 4,096k + 30 to 4,096k + 481 and can reach into the
nominal rows on either side.

**Palette rule.** Each palette is derived once from the band's roster biome,
not hand-tuned, so the terrain follows the roster and `pocketAbove` is the only
per-band budget knob. A material's score is the sum of `multiplier * 100`,
rounded, over the biome's three sub-bands that may place it (`maxPlacements`
not 0). The two highest scores are the primary and the secondary; a tie goes to
the lower raw value (band 0: ice beats gold at 450). `primaryBelow` =
65,536 × primary score / (sum of both scores), in integers.

**Blend zones.** The boundary between bands k - 1 and k is the middle of a
zone `blendWidth` = 128 rows tall at each column: from 64 rows above the
boundary there to 63 rows below it. `bandBlend(atX:depth:)` gives a cell's
two bands and its `deeperWeight` toward the deeper one, `blendWeight(offset:)`
of its offset from the boundary: 0 down to 64 rows above it, 128 on it, 256
from 63 rows below it, rising at most 3 per row in between. A cell with a
weight from 1 to 255 is mixed. Only pocket ownership (and the creature roster, see
[Creatures](#creatures)) mixes; the cavern threshold, carved paths and rooms
follow the hard band, and the ambient background and light stay hard at the
boundary. The ambient temperature is hard too, in steps of a tile: a tile of
32 x 32 cells has the temperature of the band its centre cell lies in
(see [Heat](materials-reactions.md#heat)). A mixed cell's owner noise `n` (0...65,535; salt 26, lattice
128 × 64) against T = weight × 256 and S = `ownerSeamWidth` = 2,048 picks its
owner: the deeper band below T - S, the shallower band at or above T + S,
rock in between (the owner seam). The deeper band's share of the zone's pockets
therefore grows with depth, with edges set by noise instead of a straight
line, and an owner's pockets use the owner's `pocketAbove`, palette and
`primaryBelow`. No pocket lies within `pocketClearance` of a sanctuary room,
and one stands at every boundary, so a zone's pockets lie to both sides of its
room.

**Seams.** A pocket cell picks its material from a selector noise in
0...65,535: primary below `primaryBelow` - 1,280, secondary at or above
`primaryBelow` + 1,280, rock in between (the material seam). The selector
changes too slowly to cross that gap between 8-adjacent cells, so a band's two
materials never touch. Pockets of the two bands of a blend zone never touch
either, through the owner seam: between 8-adjacent cells T changes by at most
1,280 (a boundary moves at most one row per column, so the offset changes by at
most 2 and the weight by at most 5) and the owner noise by at most 2,304 (768
per column, 1,536 per row), while two cells of different owners need noises
more than 2S - 1,280 = 2,816 apart. A mixed cell beside an unmixed one is
safe the same way: beside the shallower band T is at most 1,280, so the deeper
band cannot own it, and beside the deeper band T is at least 64,256, so the
shallower band cannot.

**What generation guarantees.** No two different palette materials are
8-adjacent when the world generates, so loading terrain starts no reaction
between pockets of different materials. Pockets are not walled off from
anything else: they can border caverns, and a material that reacts with rock
does so as soon as its chunk is simulated. Magic liquid turns its own rock
walls into sand, water, oil, pitch, fire, steam and finally empty, and acid
dissolves them, so the load of band 7 grows on entry. These are material-pass
changes, so they revert when the chunk is evicted.

**Queries.** `band(at:)` gives the band of a cell (0 above the world, 7 below
it), `biomeName(at:)` its roster name, `bandNames` the eight names in order,
`bandCount` their number, and `pocketMaterials(band:)` the band's primary then
secondary. `band(at:)` is the hard band; `bandBlend(atX:depth:)` and
`pocketOwnerBand(for:atX:depth:)` (nil on the owner seam) give the blend and
the owner of a pocket cell, for the creature roster and tests.

Pocket cells are the only cells the generator produces that act every tick
(empty and rock never act), so `pocketAbove` sets the streamed world's tick
cost. It is sized between two bounds. From below, the acting-cell budget
([Budget](#budget)): a lower threshold makes more pocket cells. From above, what
the player sees: at least half of the 427 × 267 views along every band's
gallery hold 64, 7, 64, 64, 64, 64, 10 and 32 or more cells of the band's two
pocket materials for bands 0 to 7 (`testGalleryViewsShowTheirBandsPockets`);
bands 1, 6 and 7 show fewer because their acting cells multiply. Pockets come in clumps, so a single
view, a gallery's start included, can show fewer. Bands 2 to 5 share one
threshold, because the deeper palette's share must rise with the owner's across
their boundaries. The blend zones charge each pocket material the smallest
factor of the bands that hold it, so pitch, shared by bands 1 and 2, is charged
band 2's factor.

### Sanctuary rooms

Each band boundary k = 1...7 holds one room (`sanctuaries[k - 1]`, a
`StreamedSanctuary`), built once in `init(seed:)` from the corridor and the
boundary alone, so a room is as pure a function of the seed as every other
cell. The guide corridor enters it through the ceiling and leaves it through
the undercroft floor.

- **Crossing depth** `dc`: the first depth d in 4,096k + 64 ... 4,096k + 448,
  scanning down, at or below the boundary at the corridor's column
  (`bandBoundaryDepth(k, atX: corridorCenterX(atY: -1 - d))`). The boundary
  never lies below 4,096k + 448, so the scan always finds one. Just above
  `dc` the corridor column is in band k - 1, at `dc` in band k.
- **Columns:** `cx` = the corridor center at `dc`. `outer` spans
  cx - 76 ... cx + 76; cx - 76 ... cx - 73 and cx + 73 ... cx + 76 are shell
  on every row; the interior is cx - 72 ... cx + 72.
- **Rows** (depth relative to `dc`): ceiling -34 ... -31, shell except the
  corridor's own cells (within 12 columns of its center on that row); hall
  -30 ... +9, empty; hall floor +10 ... +13, shell except the exit hole
  `exitX` ± 6; undercroft +14 ... +31, empty; undercroft floor +32 ... +35,
  shell except the corridor's cells. `outer` is 153 × 70 cells, the hall
  interior 145 × 40. The undercroft's 18 rows hold her 16-row body with
  2 rows to spare, so a loose cell on its floor does not stop her.
- **Exit hole:** `undercroftExitX` is the corridor center at `dc` + 32. With
  s = 1 when it lies at or right of `cx`, else -1, `exitX` = cx - 56s: the
  hole sits on the side away from the undercroft floor's opening, so a
  character that drops through it lands on the undercroft floor and walks to
  the opening.
- **Material:** the shell is `.sanctuaryWall`, which no write, blast,
  projectile or creature removes. Inside `outer` the room decides every cell
  (layer 2), so no corridor, gallery, cavern or pocket shows through.
- **Clearances:** no pocket lies within `outer` grown by `pocketClearance`
  (24 cells, box distance), and no planned creature body comes within
  `creatureSafeDistance` (50 cells, box gap) of `outer` (see
  [Creatures](#creatures)).
- **Lookups:** `material(at:)` tests only room k for a cell at depth d with
  k = d >> 12 and d & 4,095 in 6 ... 507 (every row of room k grown by the
  clearance), and `materials(in:)` lists the rooms whose grown `outer` meets
  the rectangle, keeping its fast path for the rest. `sanctuaryIndex(containing:)`
  returns the index of the room whose interior holds a cell.

## Residency

`StreamedWorld` owns a residency-gated `Simulation` whose chunk table covers
`worldChunks`. The table is a flat array of chunk references (8 bytes per
chunk, 1 MiB, allocated once and never scanned per tick): every per-tick and
per-snapshot loop iterates a sparse index of allocated slots instead
([core grid](core-grid-commands.md)). Construction allocates no cell storage.

Radii are Chebyshev distances in chunks from the focus cell's chunk:

| Constant | Value | Meaning |
| --- | --- | --- |
| `simulatedRadius` | 4 | the 9 × 9 chunks passed as `activeChunks` to each tick |
| `visibleRadius` | 4 | a 427 × 427-cell view around the focus lies inside it |
| `wantedRadius` | 6 | chunks installed when missing |
| `keepRadius` | 8 | chunks beyond it are evicted |
| `maxInstallsPerTick` | 4 | install cap per tick (budget 1...4) |
| `maxFocusStepPerTick` | 8 | declared camera speed, cells per axis per tick |

Resident chunks at distance 5 to 8 keep their cells but are frozen: they are
not simulated and draw no random numbers.

**Gate.** A gated simulation allocates a chunk only at a resident position;
every writer reaches cells through one allocation path, so writes into
non-resident chunks are dropped (entities read non-resident space as empty,
and their deposits there are lost). Every gated `advance` requires an active
region whose every chunk is resident (`activeRegionRequired`,
`activeRegionNotResident`), checked before the tick changes anything. Saving
and loading a gated simulation throw `unsupportedForStreamedWorld`.

**Install and evict.** Installs and evictions happen between ticks. An install
validates the content fail-closed (4,096 cells; empty cells carry no thermal
or motion state), marks the chunk resident, and stores its cells when any is
non-empty, sharing the content's buffers; the chunk is published as dirty that
tick. An eviction takes the chunk's content (sharing its buffers), deallocates
it through the removed-chunk path so it is published as removed, and returns
its external-write flag. Neither draws random numbers.

**No edge wake on install.** In the phased material pass every acting cell
of an active chunk lies inside a phased unit, whatever the chunk's dirty
rect, and a non-acting chunk holds only cells that never move. A unit's reach
takes a writable entry for a resident neighbor inside the active region, or a
provisional one for an empty neighbor inside it, so a grain at a chunk edge
moves into a chunk installed beside it as soon as that chunk is active. The
end of every tick wakes sleeping acting chunks, and nothing targets chunks
outside the active region (resident ones there are read-only). Waking an
installed chunk's neighbors would change nothing, so installs do not do it;
`testRestingSandAboveNewlyActiveChunkFallsWithoutNeighbourWake` pins the
behavior.

**Schedule.** The material pass runs with
`SimulationSchedule.phased(workers:)`. `StreamedWorld` and `StreamedRun`
take `workers:` (1...64, default 1; anything else throws
`SimulationError.invalidWorkerCount`, after the install budget check) and
report it as `workerCount`. Results do not depend on the count: random
state, dirty and removed sets, step reports, snapshots and digests are equal
for every count. The app host uses `SimulationWorker.hostPhasedWorkerCount`.

## Streaming steps

A plan is computed from residency, the store and the generator only, and
mutates nothing:

- **Evictions:** resident chunks farther than `keepRadius`, in (y, x) order.
- **Installs:** missing chunks within `wantedRadius`, in (distance, y, x)
  order, truncated to the install budget.
- **Ceilings:** the planned resident set must hold at most 16 generation
  chunks, 1,024 simulation chunks and 4,194,304 cells, or the plan throws
  `ceilingExceeded`.

`advance(focus:)` validates the focus (`notStarted`, `focusOutsideWorld`,
`focusStepTooLarge`), plans, runs `Simulation.advance(activeChunks:)` over the
simulated region of the previous focus, then applies the plan and returns a
`StepReport` (installed, installed from the store, evicted, stored, `Stats`).
The tick changes neither residency nor the store, so the plan computed before
it is still valid after it. Every throw leaves the world unchanged; apply-phase
failures are invariant violations and stop the process instead of leaving a
half-applied step. `stream(focus:)` is the same step without a tick and is
allowed on a fresh world. `recenter(on:)` is the only jump: it plans every
eviction and every wanted chunk without a budget (the loading step, outside
the tick budget) and is rejected (`commandsPending`) while material commands,
queued explosions or brush work are pending; these are the only queued writes
it rejects. An in-flight projectile is an entity: after a jump its writes to cells
that are no longer resident are dropped like any write outside residency.
`stream(focus:)` and the priority `stream` do not wait for queued brush work:
the part of a stroke that reaches a chunk they evict is dropped, as for queued
commands.

Writers go through the world and require a resident cell
(`positionNotResident`): `enqueue` (only for the next tick,
`commandTickNotNext`), `spawnProjectile` (origin), and the internal
`queueExplosion`. The brush writers
([brush work](core-grid-commands.md#brush-work)) also take only the next tick:
`enqueuePaintedBlast` needs a resident centre, and `enqueuePaintStroke` throws
`notStarted` before the first focus and writes only inside `simulatedRegion`,
whatever its end points.

**Visibility.** At the declared speed and cap every chunk within
`visibleRadius` is resident on every tick, so the simulated region is always
resident and no visible chunk is missing. With chunk side 64, speed v = 8, cap
K = 4, wanted radius R = 6 and keep radius 8: the focus chunk moves at most
one chunk per tick; a run of steps that leaves a wanted chunk missing lasts at
most 6 steps (over 7 such steps the focus stays within two adjacent chunk
coordinates per axis, so at most 27 wanted chunks can be new while 7 steps
install 28); a chunk becomes wanted at distance 6 and needs at least 65 cells,
9 ticks, to reach distance 4. A 427-cell view spans at most ±4 chunks. The
proof must be redone when a constant changes: 4R + 3 < K (⌊63 / v⌋ + 1),
⌈65 / v⌉ greater than the longest backlog run, `visibleRadius` ≤ R - 2 and
`keepRadius` ≥ R + 1. Installs land outside the region of the tick just run;
an installed chunk can be at distance 4 from the new focus and simulated on
the next tick, which is safe because every acting cell of an active chunk lies
inside a phased unit, whatever the chunk's dirty rect.

**Ceilings.** Resident chunks stay within distance 8: at most 17 × 17 = 289
simulation chunks (1,183,744 cells), spanning at most 3 × 3 generation chunks.
`ceilingExceeded` is therefore unreachable with the shipped constants; tests
reach it through lowered internal ceilings.

## Priority-driven residency

The focus steps above load by distance from the focus cell. Priority steps
load by what the camera sees: they take the camera's visible `ChunkRegion` and
the `[ChunkPosition: ChunkPriority]` map that `ViewportTracker.update` returns
for it, so the world holds the chunks the camera needs and nothing more.
`SimulationCore` imports neither: the region and the map are plain inputs.
Three overloads sit beside the focus ones, with the same call rules:

```swift
recenter(on focus: CellPosition, visible: ChunkRegion, priorities: [ChunkPosition: ChunkPriority])
advance(focus: CellPosition, visible: ChunkRegion, priorities: [ChunkPosition: ChunkPriority])
stream(focus: CellPosition, visible: ChunkRegion, priorities: [ChunkPosition: ChunkPriority])
```

A host builds the inputs once per step: `visible` is the viewport's visible
chunk range, centred on the focus, and `priorities` is one
`ViewportTracker.update` over `visible` grown by `priorityKeepGap` (5) chunks
on every side, so the map covers at least `visible` grown by 4. Each run needs
its own fresh tracker. `StreamedWorld.chunkGap(_:to:)` is the Chebyshev gap in
chunks from a chunk to a region: 0 inside it, otherwise the larger per-axis
distance to its nearest column or row (it saturates at `Int.max`).

**Validation.** Every throw leaves the world unchanged. The order is:

- `advance`: `notStarted`, the focus step (`focusOutsideWorld`,
  `focusStepTooLarge`), `visible`, `priorities`, the plan (`ceilingExceeded`),
  the tick (`activeRegionNotResident`, still before any change), then apply.
- `stream`: the same without `notStarted` and without the tick; a fresh world
  checks only that the focus is in the world.
- `recenter`: focus in the world, `commandsPending`, `visible`, `priorities`,
  the unbudgeted plan, then apply.

`invalidVisibleRegion(region)` means `visible` does not contain the focus
chunk or extends more than `visibleRadius` (4) chunks past it on an axis,
unclipped; a region wholly outside the world always fails. Parts of `visible`
outside the world are allowed and ignored. `visibleChunkNotCritical(chunk)`
means an in-world chunk of `visible` is absent from the map or not `.critical`;
the first offender in (y, x) order is reported.

**Policy.** A plan reads only residency and its inputs and mutates nothing:

- **Evictions:** resident chunks whose gap to `visible` exceeds
  `priorityKeepGap` (5), in (y, x) order.
- **Wanted:** map entries that are `.critical` or `.high`, inside the world, not
  resident, and within `priorityLoadGap` (4) of `visible`. `.low` and `.frozen`
  entries, entries outside the world and entries beyond the load gap are
  skipped whatever the map says.
- **Installs:** wanted chunks in (priority, gap, y, x) order, `.critical` before
  `.high`, truncated to `maxPriorityInstallsPerTick` (8). `recenter` has no
  budget.
- **Ceilings:** the same check as focus steps (shared code), with the same
  errors.

The keep gap is one larger than the load gap, so a chunk that sits at the edge
of the load band does not install and evict on alternating ticks. Nothing is
evicted until its gap passes 5, and a chunk installed at gap 4 has one chunk of
slack. Apply is unchanged and sets the focus, so the simulated region (9 × 9
chunks around the focus chunk) follows the camera; a tick still simulates the
chunks around the previous focus, and no priority gates a tick.
`StepReport.installed` is in install order: (distance, y, x) for focus steps,
(priority, gap, y, x) for priority steps. `Stats.installBacklog` keeps its
focus-window meaning (missing chunks within `wantedRadius`) and is not a drain
signal for priority steps.

Focus and priority steps may be mixed on one world; each evicts by its own
rule, so a priority step evicts chunks that a focus step installed beyond the
keep gap, and a focus step evicts chunks beyond `keepRadius`. The visibility
guarantee below covers a run of priority steps that starts with a priority
`recenter`.

**Visibility.** At the declared speed and the cap of 8, after every priority
step every chunk of the protected set Q is resident: the in-world part of the
visible range together with the simulated region. With chunk side 64, speed
v = 8, load gap L = 4 and cap K = 8:

1. Containment. A `FixtureViewport` whose two edges are both in 130...427
   cells has a visible range inside the focus chunk ± 4; an edge of at least
   258 cells covers the focus chunk ± 2 and an edge of at least 130 covers
   ± 1. So Q lies inside `visible` grown by r chunks, r = 2 when the smaller
   edge is at least 258 cells, and r = 3 when it is below 258 (and at least
   130). Residency follows the square `StreamedRunCamera` view, not the
   drawable, so a drawable wider than about 3.3:1 (32:9 shows 120 rows), though
   outside this domain, stays covered by the proof for 427 × 427.
2. Entry. Each bound of the visible range moves at most one chunk per tick,
   and a chunk becomes wanted only at gap exactly L, at most 7 cells past the
   load boundary.
3. Lead time. A wanted chunk needs at least 64 (L - r) - 7 cells to enter Q,
   which is T = 16 ticks for r = 2 and T = 8 ticks for r = 3.
4. Backlog. A run of steps that leaves a wanted chunk missing lasts fewer than
   T steps, so every chunk is installed before it enters Q. A chunk evicted
   and wanted again needs at least 130 cells of travel, more than 128 and than
   64, so each chunk installs at most once per window. The most chunks that
   can be wanted over n steps is
   Growth_n = (U_W + 8)(U_H + 8) - (S_W + 8)(S_H + 8), where
   U_E = ⌊(E + 8n + 62) / 64⌋ + 1 and S_E = ⌈E / 64⌉ for a camera edge of E
   cells. For r = 2 the largest value is 99 (both edges at least 386 cells) and
   93 for 427 × 267, all within the 128 that T = 16 steps of 8 installs cover.
   For r = 3 it is 58 (one edge at least 386, the other 194 to 256, including
   427 × 240 and the phone landscape view 427 × 197), within the 64 that T = 8
   steps cover.

The cap of 4 fails both regimes (64 < 99 and 32 < 58); 8 is the smallest
power of two that covers the domain. `testPriorityVisibilityInequalityHolds`
checks the inequality for every width and height in 130...427. The guarantee
holds only inside that domain (the streamed run is always inside it, since its
camera is the 427 × 427 square whatever the drawable): a camera edge below 130 cells, a resize between
steps, or a map smaller than `visible` grown by 4 is accepted when valid but
carries no guarantee. A simulated region that is not resident makes `advance`
throw `activeRegionNotResident` before any change; `stream` catches up. The
proof must be redone when `K`, the load gap, the keep gap or `simulatedRadius`
changes.

**Ceilings.** A plan stays inside `visible` grown by 5, at most 18 × 18 chunks
for a visible range of at most 8 × 8 (the 427 × 427 view): at most 16 generation
chunks, 324 simulation chunks (1,327,104 cells), and the evictions are planned in the same
step. Focus steps stay within 17 × 17. `ceilingExceeded` is reachable only
through lowered internal ceilings.

**Cost.** The plan scans the map (about 300 entries) and the resident set and
sorts the wanted chunks; nothing scans the 131,072 chunk slots. An install
taken from the [pre-generation cache](#background-pre-generation) generates
nothing on the tick. A step whose chunks are not cached generates them on the
tick: 8 installs cost about 0.5 ms at the measured 60 µs p95 per chunk, so the
step stays within the 2,000 µs streaming share of the tick budget even with no
cache hit.

### SimBenchmark `--streaming-priority`

`.build/release/SimBenchmark --streaming-priority` (exclusive of every other
mode, including `--screenshots`; a combination is a
`streamingPriorityNotExclusive` usage error) drives the world with seed
`0x5717EA3D00000001` along the 4,096-tick descent of the `--streaming` path
with a 427 × 240-cell camera (1,920 × 1,080 drawable) through
`FixtureViewport` and one `ViewportTracker` over the visible range grown by 5.
It runs the descent twice, each on a fresh world: first with
[pre-generation](#background-pre-generation) on, then with it off.
The initial fill is a priority `recenter`; each timed tick is
`advance(focus:visible:priorities:)` (plan, simulation and apply) followed by
the [creature](#creatures) step of a `StreamedCreatures` against a character
standing at the focus (`stepCreatures: true`). The camera
step, which covers the viewport, the keep rectangle and the tracker update, is
timed separately. Both streaming benchmarks run the phased
schedule at the host worker count (2 with 2 or more active cores, else 1),
printed as `WORKERS`. Each run prints these 13 lines, so the output is 26
lines:

```text
STREAMING_PRIORITY_WORLD SEED=<hex16> VIEW=<w>x<h> CAMERA_SPEED=8 INSTALL_CAP=8 LOAD_GAP=4 KEEP_GAP=5 SIMULATED_RADIUS=4 WORKERS=<n> PREGEN=ON|OFF
STREAMING_PRIORITY_FILL CHUNKS=<n> MS=<ms>
STREAMING_PRIORITY_TICKS TOTAL=<n> P50_TICK_US=<us> P95_TICK_US=<us> P99_TICK_US=<us> MAX_TICK_US=<us>
STREAMING_PRIORITY_TICK_WORK P50_INSTRUCTIONS=<n> P95_INSTRUCTIONS=<n> MAX_INSTRUCTIONS=<n> P95_REFERENCE_US=<us> BUDGET_US=8000 BOUND_INSTRUCTIONS=<n> REFERENCE_INSTRUCTIONS_PER_CPU_US=<n> MEASURED_INSTRUCTIONS_PER_CPU_US=<x.x|none> WINDOW_INSTRUCTIONS=<n> SPAN_INSTRUCTIONS=<n> BOUND=ASSERTED|SKIPPED_DEBUG COUNTER=OK|UNAVAILABLE [REASON=<text>]
STREAMING_PRIORITY_GENERATION PREGEN=ON|OFF TICK_GEN_CHUNKS=<n> TICK_GEN_TOTAL_US=<us> TICK_GEN_P99_TICK_US=<us> TICK_GEN_MAX_TICK_US=<us> CACHE_HITS=<n> HIT_RATE_PCT=<x.x> CACHE_PEAK=<n>/64 WORKER_GENERATIONS=<n>
STREAMING_PRIORITY_STEP P50_US=<us> P95_US=<us> MAX_US=<us> TRACKER_REGION_MAX=<chunks>
STREAMING_PRIORITY_RESIDENCY PEAK=<n> FIRST10PCT_PEAK=<n> FINAL=<n> SLACK=34 INSTALLS=<n> EVICTIONS=<n> STORED=<n>
STREAMING_PRIORITY_PEAKS GEN_CHUNKS=<n>/16 SIM_CHUNKS=<n>/1024 RESIDENT_CELLS=<n>/4194304 ACTING_CELLS=<n>/<budget>
STREAMING_PRIORITY_CREATURES PEAK_LIVE=<n>/162 TICKS_WITH_CREATURES=<n> KILLED=<n>
STREAMING_PRIORITY_VISIBILITY MISSING_VISIBLE_TICKS=<n> MISSING_SIMULATED_TICKS=<n> BEYOND_KEEP_AT_END=<n>
STREAMING_PRIORITY_MEMORY RSS_AFTER_FILL_MIB=<n> RSS_END_MIB=<n> GROWTH_MIB=<n> LIMIT_MIB=128
STREAMING_PRIORITY_LOAD LOADAVG_1M=<x> LOADAVG_5M=<x> LOADAVG_15M=<x>
STREAMING_PRIORITY_RESULT PASS|FAIL [REASONS=<comma list>]
```

`VIEW` is the camera's column and row count at runtime. `PEAK` is the largest
resident simulation chunk count including the fill, `FIRST10PCT_PEAK` the
largest after any of the first ⌈ticks / 10⌉ advance steps, and
`TRACKER_REGION_MAX` the largest keep region, in chunks, given to the tracker.
`INSTALLS`, `EVICTIONS` and `STORED` sum the step reports over the run (the
fill excluded).

The `GENERATION` line also excludes the fill, except `CACHE_PEAK`.
`TICK_GEN_CHUNKS` counts the installs generated on the tick. `TICK_GEN_TOTAL_US`
is their generation time summed over the run, and `TICK_GEN_P99_TICK_US` and
`TICK_GEN_MAX_TICK_US` are the p99 and maximum of that sum per tick, over every
tick. These times are re-timed after each tick on the tick thread (an estimate;
`SimulationCore` reads no clock), outside the timed tick. `CACHE_HITS` counts
the installs taken from the cache, `HIT_RATE_PCT` is
`CACHE_HITS / (CACHE_HITS + TICK_GEN_CHUNKS)` as a percentage (0.0 when both
are 0), `CACHE_PEAK` is the most chunks cached at once and `WORKER_GENERATIONS`
the worker results put into the cache. The benchmark does not pace its ticks to
a frame rate, so the workers get less time between ticks than in a paced host,
and the hit rate here is expected to understate a paced one.

Each run is judged on its own, and the process exits 1 when either run fails. A
run fails with a reason on any of: a p95 tick above the
[tick-work](#tick-work) bound (`P95`), no usable instruction counter
(`INSTRUCTIONS_UNAVAILABLE`), a residency ceiling exceeded (`CEILING`), an acting-cell peak above the acting-cell budget
(`ACTING_CEILING`), no live creature on any tick (`NO_CREATURES`), more live
creatures than `maxLiveCreatures` = 162 (`CREATURE_CEILING`), RSS growth above
128 MiB after the fill (`MEMORY`), a visible in-world chunk not resident after
a tick (`VISIBLE_MISSING`), a simulated chunk not resident after a tick
(`SIMULATED_MISSING`), a resident chunk beyond the keep gap of the last visible
range at the end (`BEYOND_KEEP`), or a final resident count above the
first-tenth peak plus 32 (`RESIDENT_GROWTH`; 32 is one row and one column of
the 18 × 15 keep shell, because the view alternates between 7 and 8 columns
and 4 and 5 rows). RSS is the peak of the process and never decreases, so only
the first run's `MEMORY` growth (pre-generation on) is independent: the second
run starts at the first one's peak. Times, RSS and load are local measurements
of the development Mac, not iPhone results.

## Background pre-generation

With `pregeneration` (the default of `StreamedWorld(seed:)`), background
workers generate the chunks the next steps are likely to install, so those
installs cost the tick a cache lookup instead of a generation. It serves both
focus steps and priority steps.

```swift
StreamedWorld(seed: UInt64, installBudgetPerTick: Int = 4, workers: Int = 1, pregeneration: Bool = true) throws
static let maxPregeneratedChunks = 64
static let pregenerationWorkerCount = 2
var pregenerationStats: StreamedWorld.PregenerationStats
// enabled, tickGeneratedChunks, cacheHits, lastStepTickGenerated,
// cachedChunks, peakCachedChunks, workerGenerations, discardedGenerations
```

`tickGeneratedChunks` and `cacheHits` count since the world was made,
`lastStepTickGenerated` lists the last step's installs generated on the tick in
install order, and the cache figures are 0 when pre-generation is off. None of
this is part of `Stats` or `StepReport`, because it depends on worker timing.
`StreamedRun` has no off switch: its world always pre-generates. Only
`StreamedWorld.init` turns it off.

**Ownership and threads.** The thread that steps the world (the tick thread)
owns the requests. It takes cached chunks during apply and, once after every
step, replaces the request list. The workers (`ChunkPregenerator`,
`Session/ChunkPregenerator.swift`) run on the global utility queue, at most 2
at once, and exit when nothing is left to generate, so no thread stays idle.
They share only the pregenerator's lock-protected state and the generator, a
pure value used outside the lock. A chunk generated on a worker is handed over
under the lock, and the cache drops its reference when the tick takes it, so
the install copies no cells. The tick never waits for a worker.

**Install.** For each planned install: the modified-chunk store first, else
the cached chunk, else generation on the tick. A worker generates a chunk
together with its creature spawn plan
(`StreamedWorldGenerator.creatureSpawns(in:)`): when the plan rolls a kind,
the plan's terrain window (the chunk and a 4-cell margin) also yields the
chunk's cells, so the terrain is generated once. A chunk installed from the
cache hands its plan to the world, which keeps it until the chunk is evicted.

**Requests.** After a step, the request list holds, most wanted first, the
chunks that are not resident, not stored and inside the world:

| Step | First | Then |
| --- | --- | --- |
| Focus | the missing chunks within `wantedRadius`, in plan order | the chunks at Chebyshev distance `wantedRadius + 1` (7) on the leading sides |
| Priority | the missing `.critical` and `.high` chunks within `priorityLoadGap`, in plan order | the chunks at gap `priorityKeepGap` (5) from `visible` on the leading sides |

The leading sides follow the last non-zero focus movement on each axis, with
the corner included when both axes lead. A `recenter`, or a `stream` on a fresh
world, is a jump: it has no leading side. Both rings lie inside the keep range.
The camera moves at most 8 cells per tick, less than a chunk, so the next
step's load band lies within the current band and its leading edge. A focus
step is served wholly from the cache when the workers have finished, the
previous step was an `advance` or a `stream` from a focus, every non-zero
movement of this step has the same sign as the travel direction and the previous
request list fit the bound. Otherwise (the first step after a jump, a new
direction, a reversal, or workers that are behind) some chunks are generated on
the tick. A priority step may still generate a chunk on the tick, because the
caller can change `visible` and `priorities` independently of movement.

**Bound.** At most `maxPregeneratedChunks` (64) chunks are cached or in flight,
counted together; requests past the first 64 are cut, and a full cache stops
the workers. A cached chunk that leaves the request list is dropped, and a
worker result that is no longer requested is discarded. One chunk is 4,096
cells of 21 bytes (material 1, thermal state 12, velocity 4, travel remainder
4), 86,016 bytes, so the cache holds at most 5,505,024 bytes (5.25 MiB) of
chunk content, plus up to 2 chunks in flight and each chunk's plan of at most
2 spawns. This is outside the residency ceilings.

**Shutdown.** Copies of a `StreamedWorld` (and of a `StreamedRun`) share one
pregenerator, which only affects each other's hit rate. Releasing the last copy
shuts it down: the cache empties, and a worker that is generating finishes that
one chunk, discards it and exits.

**Determinism.** Plans, evictions and install order never read the
pregenerator, and a chunk's content and creature spawn plan are pure functions
of the seed and its position. The store is read first and a stored chunk is never requested.
Workers draw no random numbers and write nothing to the simulation. So random
state, dirty and removed sets, step reports, snapshots and digests are equal
with pre-generation on or off, whatever the workers' timing; only the split
between cache hits and tick generation changes.

## Streamed run in the app

`StreamedRun` (`SimulationCore`, `Session/StreamedRun.swift`) is the session
the app uses to walk the streamed world. It owns a `StreamedWorld`, a
`FixtureCharacter`, the character's `PlayerVitals` (health, outcome and
damage causes under Cave Run's contact and fall rules, plus creature bites,
blasts and shots) and the planned [creatures](#creatures) of the simulated
chunks (`creaturePopulation`, published as `creatures`), the run's gold
(`runGold`, `pickups`) and the cosmetic witch rig (`witchBody`), and nothing
else: no perks, flask, statuses or level exit, and nothing to spend the gold
on. It saves to the same three slots as a Cave Run
([save format](save-format.md), "Streamed run (NRSW)"), without its
living creatures. Cave Run stays the default; the streamed run is opt-in through the
entry key below.

```swift
typealias StreamedRun.Residency = (visible: ChunkRegion, priorities: [ChunkPosition: ChunkPriority])
StreamedRun(seed: UInt64, start: StreamedRun.Start = .spawnPad, workers: Int = 1,
            residency: (CellPosition) -> StreamedRun.Residency) throws
mutating func advance(input: CharacterInput,
                      residency: (CellPosition) -> StreamedRun.Residency) throws -> StreamedWorld.StepReport
// builds the CharacterInput and calls advance(input:residency:)
mutating func advance(horizontal: Int, jump: Bool, heldJump: Bool = false,
                      residency: (CellPosition) -> StreamedRun.Residency) throws -> StreamedWorld.StepReport
// the collapse step of a dead run's witchBody without blasts and currents, which advance
// applies too: one of the two per tick
mutating func advanceCollapse()
mutating func paint(_ material: Material, at position: CellPosition) throws -> Bool
mutating func enqueuePaintStroke(from: CellPosition, to: CellPosition, radius: Int, material: Material) throws
mutating func enqueuePaintedBlast(center: CellPosition, radius: Int) throws -> Bool
mutating func castSpell(blueprint: ProjectileBlueprint, origin: CellPosition, toward: CellPosition) -> UInt64
static func focus(forCameraCenter center: CellPosition) -> CellPosition
// state: seed, start, spawn, world, character, snapshot, lastReport, vitals,
// usedSanctuaries, sanctuaryIndex, runGold, pickups, stateDigest, currentTick,
// focus, residentChunks, incrementalSnapshot, biomeName, witchBody,
// isCollapseFinished

protocol StreamedRunResidencySource: Sendable {
    mutating func residency(focus: CellPosition) -> StreamedRun.Residency
}

// GamePresentation (StreamedRunCamera.swift)
StreamedRunCamera()   // : StreamedRunResidencySource
static func viewport(focus: CellPosition) -> FixtureViewport
static func visibleChunks(focus: CellPosition) -> ChunkRegion
mutating func residency(focus: CellPosition) -> StreamedRun.Residency
```

`biomeName` is the roster name of the band the character's center lies in.
`sanctuaryIndex` is the index of the sanctuary room whose interior holds the
character's camera center, if any; `usedSanctuaries` has bit i set once room
i has healed the character (or found it at full health).
`stateDigest` folds the snapshot digest, the health in thousandths, the
outcome (0 playing, 1 died) and `usedSanctuaries`, one FNV-1a word each from
0, then the creature population and last the live debris
([debris words](snapshots-digest.md#debris-words)): what a replay pins.
`witchBody` is the witch's ragdoll, cosmetic and in neither the digest nor a
save ([Witch body of a run](ragdoll.md#witch-body-of-a-run),
[What of her moves material](ragdoll.md#what-of-her-moves-material)). A blast
that reaches her takes off her hat; while she lives, besides touch and time, it
returns when it leaves the simulated region and when she enters a sanctuary
([Hat off her head](ragdoll.md#hat-off-her-head)). Once she is dead the body
collapses for at most 180 ticks while the world goes on, until
`isCollapseFinished` ([Death](ragdoll.md#death)).

**Start modes.** `StreamedRun.Start` is `.spawnPad` (default),
`.corridor(depth:)` (80...32,000) or `.gallery(band:)` (0..<8); an out-of-range
value throws `StreamedRunError.invalidStart`. Positions come from the
generator alone. `.spawnPad` stands the character on the generator's planned
`spawnPad` under the spawn room (floor row -73; see [Generator](#generator)).
`.corridor` puts the character's lowest row at that depth and centers it on the
guide corridor at the body's center row, so the whole body is inside the
corridor however far it leans over the body's height; a body that would meet a
sanctuary room's `outer` (depths `dc` - 34 ... `dc` + 41) stands on the room's
hall floor instead, centered on the corridor column of the hall's top row.
`.gallery` starts at x = 9,214, 8 cells below the band's gallery center row.
`init` builds the world, places the character, asks `residency` once for the
start focus and runs the priority `recenter`, so every in-world `.critical` and
`.high` chunk within `priorityLoadGap` (4) of the visible region is resident
before any tick (up to 16 × 16 = 256 chunks). `recenter` is only ever called
there, never mid-run.

**Input.** `advance(input:residency:)` is the one tick implementation;
`advance(horizontal:jump:heldJump:residency:)` builds a `CharacterInput` and
calls it. `CharacterInput` clamps `horizontal` to -1...1. The clamp changes no
outcome, because the character reads only the sign of `horizontal`, so both
entry points give the same state for the same values.

**Tick order: character, camera, world, vitals.** `advance` moves the
character against the previous step's snapshot, asks `residency` for the focus
of the new camera center, calls `StreamedWorld.advance(focus:visible:priorities:)`
with the result, and only then commits the character and the new snapshot.
The body of a witch who was alive when the tick began then follows her on the
committed world. The material her move threw up
([body splash](character.md#body-splash)) is worked out on the snapshot the move
read and queued at the end of the step, only while the run is still playing, so
the next world tick applies it. A step that ends with a dead character drops every
queued write instead, a queued throw included.
Cave Run does the opposite (it ticks the material world, then moves the
character), because it has no focus. The streamed world needs the post-move
camera center to pick the next focus, so the character must move first; the
character still reads a complete snapshot, the one the last step published.
The character's body becomes the world's `ownerBody` before the world
ticks. After the commit a living character takes Cave Run's material contact
damage on the new state (lava 142 and acid 236 thousandths per body cell once
lava, acid and fire together reach 2 cells; fire a flat 33 per tick from one
cell), then fall damage for a landing this tick (`PlayerVitals`) unless the
camera center lies in a sanctuary room's interior. A living character in a
room whose bit in `usedSanctuaries` is clear then sets the bit and returns to
full health (`PlayerVitals.restoreFullHealth`, which never lowers health and
never revives); each room heals once per run. Only
resident cells hurt: a cell in a chunk that is not resident reads as empty,
whatever the generator or the store holds there. Cave Run's burning and poison
statuses have no streamed counterpart. A dead character no longer moves;
`residency` is still called once per step and the world keeps ticking and
streaming around the last focus. The step is transactional: a throw leaves
the run, its vitals and `ownerBody` unchanged, and `residency` is not
called when the character's move throws. Per-tick displacement is at most 1
cell across and 6 cells up or down (a 3-cell step-up plus a 3-cell velocity
step), within `maxFocusStepPerTick` (8).

**Gold.** `runGold` is the total collected, saturating at `Int.max`; `pickups`
are the drops not yet collected, gold only, in ascending id order. Both are
saved. Gold comes from two sources under Cave Run's rules, and only a living
character collects it:
- *Gold cells.* The gold cells within the collect radius (Chebyshev, 1 cell
  times `perkGoldMagnetMultiplier`) of the character's body before its move are
  queued as removals, and each pays 1 once the world has ticked. The removals
  are spell commands and take only the room left in the tick's budget
  (`Simulation.maxSpellCommandsPerTick`), so every paid cell is removed and the
  rest is collected on a later tick.
- *Kills.* After the creature step, the gold of each dead creature's
  `LootTable` drops becomes pickups above it, once per death; other drops are
  discarded. At most `CaveRun.maxLivePickups` exist, the oldest going first.
  After the damage of creatures a living character's pickups move and are
  collected: each falls one cell per tick while the cell below is resident,
  inside the world and does not block the character (over a cell that is not
  resident it holds still), is credited within the collect radius of the body,
  and expires after `PickupEntity.lifetimeTicks`.

Brush strokes apply before commands. If a stroke covers a gold cell on the tick
that cell is collected, the gold is still paid and the stroke's material there
is erased, except the indestructible sanctuary wall, which stays in the cell.
Gold painted with the brush counts like natural gold, so a player can farm it;
this is intended while painting is available in streamed runs.

**Residency is a closure.** The world receives two plain values, the visible
`ChunkRegion` and the priority map, so `SimulationCore` imports no
presentation. The run takes a function of the focus instead of the values
because only `StreamedRun` knows the clamped focus after the character's move:
a region built from the pre-move focus can be one chunk stale, and the world
then rejects it (`invalidVisibleRegion`).

**Camera.** `StreamedRunCamera` is the app's residency input. Its viewport is a
427 × 427-cell `FixtureViewport` on the focus, and each `residency(focus:)`
makes one `ViewportTracker.update` over the visible chunks grown by
`priorityKeepGap` (5) on every side. The tracker records motion, so the call
happens exactly once per run step and every run starts with a fresh camera.
The worker replaces its camera at each streamed run start and keeps the
advanced copy only when the step succeeds, so a throwing step leaves run and
camera unchanged. The camera conforms to `SimulationCore`'s
`StreamedRunResidencySource`, so `StreamedSandboxRunner` and
`SandboxScenario.endStateFingerprint(streamedResidency:)` take a fresh camera
from their callers and the scenario library still imports only
`SimulationCore`.

**Residency policy.** The run streams by the
[priority steps](#priority-driven-residency): `.critical`, then `.high` chunks
within gap 4 of the visible region install at most 8 per tick (the whole set,
up to 256, at the start), and resident chunks beyond gap 5 are evicted. The
visible region is the 427-cell square around the focus, not the drawable's
size: every view the host draws lies inside it, so replay and tick do not
depend on the window size. A run meets the conditions of that section's
visibility guarantee (both camera edges 427, focus steps within 8, a priority
`recenter` first). The drawn camera also lags the character, modelled as up to
16 cells (it interpolates between two published frames, plus up to 8 cells of
shake). A view grown by 16 cells reaches at most 1 chunk past the visible
region, and such a chunk is `.critical`. The 16-cell figure is an assumption,
not an enforced bound: if the renderer misses ticks the lag grows with the
tick gap.

**Focus = camera center, clamped for a 427-cell view.** `focus(forCameraCenter:)`
clamps x to 213...16,170 and y to -32,554...-213, the center range that keeps a
427 × 427-cell `FixtureViewport` (`StreamedRun.viewEdgeCells`, pinned equal to
`FixtureViewport.longEdgeCells` by a test) inside `worldCells`. The host camera
clamps the same way, so any view it draws (every shorter or narrower view lies
inside the 427 view) is within 4 chunks of the focus (verified by
`StreamedViewportTests`). The clamp is 1-Lipschitz, so the focus never moves
faster than the camera center, and the focus step stays within
`maxFocusStepPerTick`. Using the unclamped camera center would be wrong at the
world's top and sides: the camera clamp can put the view up to about 213 cells
away from the character, so the visible region would be centred about 3 chunks
from the view on screen and the load gap would be spent on that offset instead
of being lead time for movement. The character itself is always inside the
view.

**Writers.** `paint` and `castSpell` go through the world's writers. A write
to a non-resident cell is dropped and never allocates: `paint` returns false
(for a non-resident cell, or a blocking material that would land in the
character's body, the Cave Run rule) and changes nothing; `castSpell` returns 0
when the origin is not resident. A paint is enqueued for the next tick, as are
brush strokes (clipped to the simulated region, blocking material skipping the
character's body) and painted blasts (`false` for a non-resident centre or a
tick that already has one). Once the character is dead every writer refuses:
`paint` and `enqueuePaintedBlast` return false, `castSpell` returns 0 and a
stroke queues nothing. The
run never drains the dirty or removed sets: the next tick clears them, and the
host reads `incrementalSnapshot` from the run after each step. As in Cave Run,
`ownerBody` is the character's body each tick, so a shot with an owner
(player or creature) passes through it unless it has friendly fire.

**Residency mask.** The host's `SnapshotBundle.residentChunks` is
`Set<ChunkPosition>?`: the chunks the world holds as resident (at most 324),
nil for Cave Run (host-only, never saved). A gated simulation allocates only
non-empty chunks, so a resident chunk whose cells are all empty is absent from
`snapshot.fullKeys`; the mask is what lets the renderer tell "resident and
empty" from "not loaded". On the tick a chunk is evicted it leaves the mask
and `fullKeys` together.

**Renderer rules** (`ChunkAtlasPlanner.plan(..., residentChunks:)` and
`ChunkAtlas.retainOnly(..., residentChunks:)`). With a nil mask the plan is the
Cave Run plan. With a mask: a chunk is retained only if the snapshot holds it,
it is in the mask and it was not removed this tick, so the visible-region
safety net does not apply, and the chunk is evicted the same tick it is removed
or leaves the mask or the snapshot, even inside the visible region. Only
chunks the snapshot holds are uploaded. `unloaded` is the visible region minus
the mask; `UnloadedChunkFill` paints those chunks dark magenta
(`0x2b0d2bff`, distinct from every biome background, every material and an
empty resident chunk) after the base layer and before the overlays. Under a mask the
shimmer re-upload is limited to the chunks of the drawn view, and the material
discovery scan (`MaterialDiscoveryScan`) to those of the 427-cell view around
the focus (`StreamedRunCamera.visibleChunks`).

**Entry key.** `noirpx.settings.debug.streamedRun` (`SettingsStore`, read once
at init) takes `spawn`, `corridor:<depth>` or `gallery:<band>`; anything else,
including an out-of-range number, is ignored. The title screen's Streamed Run
button starts at that start, or at the spawn pad without one. With the key set
(`-noirpx.settings.debug.streamedRun spawn` as a launch argument, or
`defaults write`), New Run is always streamed. Without it, New Run keeps the
mode of the current run. Restart always does; the run sits behind the loading screen while the start
recenters.

**Depth readout and map.** Both are presentation-only and read published
bundles; the run itself is unchanged. The HUD's readout shows the biome
name, or `Sanctuary` inside a room, above
`Depth <n>`, n = `StreamedWorldMap.depth(forWorldY: y)` = -1 - y for the
character's position: cells below the world's top edge (0 at y = -1, about
71 on the spawn pad), with no clamp or offset. `M` (or `MAP` on touch) opens
the explored map: `StreamedWorldMap` keeps one bit per 16 × 16 cell block,
so the map row of world row y is (-1 - y) / 16 and its column x / 16, both
clamped into the world (1,024 × 2,048 blocks, 262,144 bytes allocated once,
under `retainedByteCap` = 524,288). `GameModel` reveals the blocks under the
camera view, clamped to the world as the renderer clamps it, on every
streamed bundle. The map is reset on every run start (a new `runGeneration`,
even with the same seed and start), dropped for a Cave Run or on return to
the title, and never saved. Layout and drawing are in
[hud.md](hud.md#explored-world-map).

**Known limits.**
- Save & Quit writes the streamed run to the chosen slot as NRSW
  ([save format](save-format.md), "Streamed run (NRSW)"), its vitals, gold
  total and uncollected pickups included. Continue or Load of that slot resumes it, and Restart and New Run
  then stay streamed and start at full health; loading a Cave Run slot starts
  a Cave Run whatever mode was running. A save holds all live debris, held
  debris in stored chunks included, and the queued body splash. It does not
  hold the explored map, or projectiles and explosions in flight.
- A save holds which planned creatures were killed, not the living ones. In a
  loaded run a killed creature stays dead and does not pay its gold again; a
  living one returns at its planned place with full health. The load leaves
  out the spawns within 50 empty cells of the player ("Restore" below), so a
  player who stands still is not hurt by a creature that appears beside her;
  creatures farther away may walk up to her. Split children and called minions
  are not in the plan: they vanish on load. The gold that split children had not
  yet dropped is lost with them, because the killed parent stays dead.
- Save & Quit of a dead run is refused with "Save failed: Run has ended" and
  leaves the slot unchanged, so a dead run never resumes.
- A save made while brush strokes or commands wait for the next tick that the
  codec cannot hold yet (a queued explosion among them, a creature's blast
  included) is refused with "Save failed: resume a moment, then retry" and
  leaves the slot unchanged; the work clears within a few ticks.
- The core run takes creature, contact and fall damage and can die. The HUD
  and the published bundle carry its health and gold, also after loading a
  saved run, and a death opens the death screen with the depth, the gold and
  the cause; the run then publishes nothing more until Restart or New Run. The
  Cave Run-only values stay neutral (level 1, kills 0), so the death summary
  shows those. The explored map has no points of interest, biome lines,
  scrolling or zoom, and resets with every run.
- The view is modelled as a 427 × 427 square, not the drawable: a window that
  is shorter or narrower than the square holds chunks it never shows.
- Explosions of creature projectiles are drained inside `Simulation`'s tick,
  never reach the creature step's queued blasts and so never hurt the streamed
  player; a direct hit still counts as `.creatureProjectile` damage. Ranged
  kinds are rostered from band 2 (spitling), band 3 (burstback) and band 4
  (turretmoth), so generated runs meet this path.
- Planned creatures appear and vanish at the simulated region's edge, 4 or
  more chunks from the focus chunk and often inside the view (see
  [Creatures](#creatures)).
- No prefetch of `.low` chunks: nothing installs beyond gap 4, whatever the
  camera's motion.
- The start fills up to 256 chunks in one unbudgeted `recenter` behind the
  loading screen.
- Up to 324 chunks (18 × 18, 1,327,104 cells) are resident; only non-empty
  ones allocate cell storage.
- Play is silent: the host installs no audio sink on a `StreamedRun`, so no
  simulation sound effect plays, and `MusicDirector` gives it no music or
  ambience bed. Only the loading and death summary music play (see
  [Host and input](host-and-input.md), "Sound effects"). Goals:
  `streamed-run-sound-effects`, `streamed-run-music-and-beds`.

**Determinism.** A streamed run is reproducible for a given seed, start, input
sequence and build, whatever the worker count: the spawn search, start
positions and focus clamp are integer and fixed-order, and nothing draws a
random number. The camera adds nothing to this key. Residency is requested
once per step for a focus that follows from the inputs, over a fixed-size
view. The tracker's motion state only separates `.low` from `.frozen`; the
world installs `.critical` and `.high` chunks, which depend on the gap to the
visible region alone, and skips the other two.
`StreamedRunReplayTests/testTwoRunsMatchFinalState` runs a 400-tick scripted
descent (a 20-cell sand stroke at tick 10, jumps at ticks 30, 31, 90, 200 and
333) at 100,000 HP, so a lethal guide-corridor landing cannot freeze the
character partway while vitals are still applied, twice on one worker and once
on each other count of `phasedReplayWorkerCounts` (2 and 4) in one process,
each with a fresh camera, requires equal final state digest, vitals,
character, resident set and store, and pins the state digest
(`GoldenDigests`: `StreamedRunReplayTests/testTwoRunsMatchFinalState` =
`0xbc0b177eeb97c368`; state
digest (snapshot, health, outcome, used sanctuaries, creature population,
debris), terrain version 8,
load/keep gaps 4/5, priority cap 8, simulated radius 4, phased schedule, workers-independent,
digest v24, 427 × 427 view focus clamp through `StreamedRunCamera`);
`scripts/replay-gate.sh` cross-checks it as a fifth absolute entry.

**Verification status.** Tests cover the core (`StreamedRun`, the replay
golden), the planner and `UnloadedChunkFill` pixel math, the viewport, the
AppleHost worker, `GameModel`, `SettingsStore`, `ChunkAtlas` and bundle, and,
in core and worker, residency of the view grown by 16 cells on every tick of a
scripted corridor descent and gallery traverse;
`scripts/checks.sh --full` runs every AppleHostTests suite in Release. The
headless-app observations cover the focus-radius residency policy (load
radius 6, keep radius 8), not the camera-priority policy: the Release app
shows the deep starts (`corridor:2048` below the surface, `gallery:0` in a
gallery) with the camera keeping the character centred while terrain scrolls
during a walk, and a renderer-side count of unloaded chunks in view reads zero
through the gallery walks and the static `corridor:2048` view. The unloaded
fill is seen on screen only by forcing one chunk unloaded in an uncommitted
build. Under the camera-priority policy, headless streamed runs (the same two
starts, seeds 13163658204222145115 and 16661834816812889748) show no unloaded
fill in single frames taken right after a movement input, judged by eye. Cost
is in the PLAN.md baselines, the material discovery scan's included. Untested
in the running app: a real window and iPhone.

## Modified chunks

A chunk is externally written when any writer outside the material pass
changes it: commands (paint, spells), thermal writes, explosions, projectile
footprints, debris deposits and rigid-body sand displacement. The flag is set at the simulation's single dirty-marking point
whenever the material pass is not running, so a new writer is covered without
listing it. Material-pass changes (falling, flowing, reactions) never set it.

On eviction an externally written chunk moves to `ModifiedChunkStore`, bounded
at `shippedBound` chunks (see **Bound** below); a streamed run's save holds the
store ([save format](save-format.md), "Streamed run (NRSW)"). An emptied
chunk is stored as all-empty content. Stored content is normalized:
empty cells carry no thermal or motion state. The simulation's writers already
keep empty cells clear, so normalization is defensive. On return a stored
chunk moves out of the store and installs flagged, restoring cells, thermal
state and motion exactly. Every other evicted chunk is dropped and
regenerates: material moved only by the simulation (sand that settled, a
pocket that drained) reverts, and mass that physics moved into such a chunk is
lost. Both are accepted inconsistencies of a big world.

**Bound.** The store keeps its positions in storage order (`order`, oldest
first; a chunk that returns and is evicted again counts as new) and holds at
most `bound` chunks, `ModifiedChunkStore.shippedBound` = 2,048 in every
shipped world. A stored chunk's buffers take `bytesPerStoredChunk` = 4,096 ×
(1 material + 12 thermal + 4 velocity + 4 remainder bytes) = 86,016 bytes, so a
full store holds `maximumPayloadBytes` = 176,160,768 bytes (168 MiB) of cell
data; `storedPayloadBytes` is the current figure, counted from buffer strides,
not process memory. The bound fits the heaviest planned dig: a 3-chunk-wide
shaft painted on every chunk row of the full depth under priority residency
keeps all 1,536 written chunks, stored or resident, and forgets none
(`StreamedWorldHeavyDigTests`).

**Revert.** The last store change of every step (`apply`, after its
evictions and installs, before the focus moves) runs
`revertOverflow(focusChunk:)`: while the store holds more than `bound`
chunks, it forgets the stored chunk with the greatest Chebyshev chunk distance
from the new focus chunk, the earliest stored on a tie. Running after the
installs means a step that stores one chunk and reinstalls another at a full
store forgets nothing. A forgotten chunk is gone: when it returns it
regenerates, unflagged, like a chunk no writer touched. The order is
deterministic: storage order and distances only, no set or dictionary order.
`Stats.revertedModifiedChunks` reports the store's `revertedCount`, the
chunks forgotten so far (saturating at `Int.max`).

## Creatures

`StreamedWorldGenerator.creatureSpawns(in:)`
(`World/StreamedCreatureSpawn.swift`) plans the creatures of one
simulation chunk as a pure function of (seed, chunk). It is integer-only and
reads only generated terrain: the chunk, the 4 cells around it
(`creatureRuleMargin`, the reach of the spawn rules) and, near the spawn pad,
the generator's planned pad, so a chunk's list never depends on
other chunks or on the order chunks are asked for. A chunk outside
`worldChunks` has no spawns. A spawn (`StreamedCreatureSpawn`) is a kind and
the bottom-left cell of its body; its identity is its chunk and its index in
that chunk's list.

**Slots.** A chunk has `maxCreatureSpawnsPerChunk` = 2 slots, so it holds at
most 2 spawns and the 9 × 9 chunks of the simulated region (radius 4) at most
162. Slot s draws from its own SplitMix64 stream, seeded by a hash of the seed,
salt 24 (`creatureSpawnSalt`; salts 1 to 23 and 26 belong to the terrain
layers, 25 to territory tiles), the chunk's x and y and s (`creatureSlotSeed`):

1. The first draw picks an anchor cell in the chunk (bits 0...11). The
   anchor's blend (`bandBlend(atX:depth:)`) picks the roster band b
   (`creatureRosterBand(blend:anchorDraw:)`): the anchor's band, or in a blend
   zone the deeper of its two bands when bits 16...23 of the same draw are
   below the deeper weight, else the shallower, so the deeper roster's share
   grows with depth across the zone at no extra draw. The roster is
   `CaveBiomeRoster` level b + 1, the biome of band b.
2. The second draw's top 16 bits are a roll in 0...65,535. Each roster entry
   weighs round(256 × countBudget × depthScaling); the first entry whose
   cumulative weight exceeds the roll is the slot's kind, and a roll past the
   total leaves the slot empty.
3. The third draw picks one of the kind's sites in the chunk uniformly (draw
   modulo site count). A slot with no site stays empty.

Slot 0 is placed before slot 1. A site is a bottom-left cell where the body
and its floor row lie inside the chunk, every floor cell blocks a character,
every body cell is empty, the site cell admits the roster band
(`creatureSiteAdmits(band:at:)`: a blend-zone cell admits either of its two
bands, any other cell its own band), body and floor row stay clear of the body
and floor row of an earlier spawn, the body keeps the safe distance below, and
the entry's rules hold (`satisfiesRules`, the rules Cave Run spawns by). A
chunk wholly inside the roster band's nominal depths skips the admission
check: every cell there has that band as its own. A precondition rejects a
roster entry that carries a rarity or metadata tag instead of spatial rules.

**Safe distance.** `creatureSafeDistance` D = 50: the largest detection radius
among rostered kinds (50, turretmoth). A body gap above D puts the two centres
at least D + 3 apart, so no planned creature starts within detection range of
the player. Territory notice, which reaches any distance inside a creature's
territory, is not bounded by D. More than D cells
separate every spawn's body from the 7 × 16 character body at every
`StreamedRun.Start` (the Chebyshev gap, counting the cells strictly between
them): the spawn pad, the gallery start of each band, and the corridor start at
every accepted depth 80...32,000. More than D cells also separate every
spawn's body from every sanctuary room's `outer`, so no creature starts in or
near a room (creatures may still walk in). That clearance covers a corridor
start moved into a room's hall; `StartExclusion` keeps D from the corridor
body at every start row, moved or not. A rostered kind whose detection
radius exceeds D fails `testSafeDistanceCoversEveryRosteredDetectionRadius`.

**Density.** Before sites are checked, a chunk expects 2 × 256 × W_b / 65,536 =
W_b / 128 spawns, where W_b is the sum of countBudget × depthScaling over band
b's Cave Run roster, spread over the 128 chunks of a default 1,024 × 512 level.
Cave Run's own budget also applies sub-band and level weights and a cap of 20;
the plan does not. The measured column is
`testSweepHoldsEveryRuleInEveryBandAndPrintsDensity` for seed
`0x5717EA3D00000001`, 4,096 chunks per band entirely inside the band's nominal
depths:

| Band | W_b | Target | Measured | Kinds placed / rolled |
| --- | --- | --- | --- | --- |
| 0 | 8.8 | 0.069 | 0.057 | crawler 88/96, scuttler 59/67, bounder 30/34, slimeskimmer 0/29, cowardmite 34/34, healmender 21/23 |
| 1 | 8.7 | 0.068 | 0.039 | basher 61/75, crawler 0/77, skitter 18/19, emberwing 1/42, suicidegrub 25/27, healmender 30/34, cowardmite 24/25 |
| 2 | 12.5 | 0.098 | 0.078 | basher 51/62, bounder 54/57, emberwing 0/18, spitling 54/61, chargeshade 59/72, splitwing 43/60, skitter 58/62 |
| 3 | 14.4 | 0.113 | 0.081 | crawler 54/55, scuttler 54/56, slimeskimmer 0/92, spitling 55/65, burstback 46/61, healmender 71/83, crystalstalker 50/55 |
| 4 | 13.2 | 0.103 | 0.082 | basher 27/35, crawler 59/66, crystalstalker 0/26, spitling 50/61, burstback 55/72, turretmoth 62/74, suicidegrub 56/62, healmender 26/30 |
| 5 | 14.0 | 0.109 | 0.092 | scuttler 83/88, slimeskimmer 0/56, spitling 53/59, burstback 68/81, turretmoth 58/67, broodmaw 41/44, cowardmite 75/80 |
| 6 | 13.4 | 0.105 | 0.070 | basher 16/18, emberwing 3/81, spitling 66/72, burstback 56/70, turretmoth 52/58, chargeshade 20/22, splitwing 49/61, suicidegrub 24/29 |
| 7 | 12.0 | 0.094 | 0.074 | bounder 28/30, crystalstalker 0/66, spitling 56/66, burstback 59/73, turretmoth 56/62, healmender 27/35, cowardmite 77/80 |

A rolled kind with no site leaves its slot empty, so the measured density
stays below the target. Slimeskimmer cannot spawn on generated terrain at all:
its `inSlime` needs a slime floor cell, but every floor cell must block a
character and slime does not. Band 7's crystalstalker needs crystal
(`inCrystal`), and no band's pockets hold crystal. Crawler in band 1, emberwing
in band 2 and crystalstalker in band 4 are not seen in this sample, and
emberwing places 1 of 42 rolls in band 1 and 3 of 81 in band 6. Lava and
gunpowder lie only in the pockets of bands 1 and 6, more than 24 cells from
every carved path, so few floors have them within 3 cells of the body
(`nearLava`), and few cavern floors have both a ceiling within 2 rows above the
body (`onCeiling`) and ice within 2 cells (`inIce`)
([placement gaps](creatures.md#placement-gaps)). These kinds take 119 of band
1's 299 rolls, which leaves band 1 at 57 percent of its target. They also take
81 of band 6's 411 rolls and 66 of band 7's 412. The ranged kinds (spitling,
burstback, turretmoth) need only `validFloor`, plus `air` for spitling and
burstback, and place 75 to 92 percent of their rolls. Bands 2 to 7 reach 67 to
84 percent of their target.

**Cost (estimated, unmeasured).** A chunk whose slots roll nothing costs two
hashes, four draws and two `bandBlend(atX:depth:)` calls: well under 1 µs. A chunk with a
rolled kind generates its 72 × 72-cell window (about 1.3 times a 64 × 64
chunk generation, 73 µs P50 in the PLAN.md baselines) and scans at most 4,096
sites per rolled slot: about 100 to 200 µs. At the roll rates above, a call
averaged over the bands takes about 10 to 20 µs.

**Generated terrain only.** The plan reads the generator, never the resident
world: a chunk the simulation changed, or one restored from
`ModifiedChunkStore`, keeps the list of its generated terrain. A planned spawn
is placed where the plan puts it, whatever the cells there are now, as Cave
Run's `requestSpawn` places one: a spawn on painted lava dies in its first step
and is recorded as killed like any other death.

### Lifecycle

`StreamedCreatures` (`Session/StreamedCreatures.swift`) holds the creatures of
a streamed run; `StreamedRun` keeps one as `creaturePopulation` and publishes
its list, in ascending id order, as `creatures`. A chunk is eligible when it
is resident and inside the simulated region (radius 4, 9 × 9 chunks). A
creature belongs to the chunk of its anchor, the bottom-left cell of its body.
After each world step, `advance(world:character:stepCreatures:)`:

1. **Evicts** the creatures whose anchor chunk is not eligible and the dead
   listed for `deathRetentionTicks` = 6 ticks, the renderer's death animation.
   Eviction is not a kill: it forgets the creature's id, health, position,
   worm excavation total and [territory](#territories) membership and patrol
   step.
2. **Populates** every eligible chunk not populated since it last became
   eligible, in ascending (y, x) order, from `creatureSpawns(in:)` in plan
   index order, through `CreatureTick.requestSpawn` bounded by `worldCells`. A
   spawn is skipped while its identity is killed or held by a listed creature,
   so a creature that wandered out of its home chunk is never duplicated. A
   spawn the live cap refuses stays absent until its chunk is populated again.
   The first pass after a load also skips the spawns near the player
   ("Restore" below).
   A new creature joins the [territory](#territories) that holds its chunk
   while that territory has a place.
3. **Steps** the creatures with `CreatureTick.advance`, the step Cave Run uses,
   while the character is playing. When the character is dead the creatures
   freeze; eviction and population still run.
4. **Records** each death: the creature stays listed for its death pose, and
   a planned one's identity joins the killed record.
5. **Evicts** the creatures the step carried out of the eligible chunks.

**Caps.** At most `maxLiveCreatures` = 162 creatures live at once (9 × 9
chunks × 2 slots); a split or summon that would exceed it is refused as in Cave
Run.
The killed record keeps at most `maxKilledSpawns` = 512 identities (more than
three simulated regions of spawns), forgetting the oldest first; a forgotten
kill returns the next time its chunk is populated. Split children and called
minions have no identity: they are never recorded, and one that is evicted or
left behind by a save never returns. A split parent's kill is recorded like any
other, and parents and children each drop their gold when they die. Saves hold
that gold (the total and the uncollected pickups) and the killed record, oldest
kill first, but neither the children nor the minions. Ids grow by `&+= 1`.

**Terrain reads.** The creature step reads and writes the world through
`StreamedCreatureCells`: a cell of a non-resident chunk reads as
`.sanctuaryWall` and refuses writes, so a body that straddles the residency
edge meets a wall there, and remains, excavation and blasts only change
resident chunks.

**Player damage.** `advance` returns the step's bites (`.contact`) and creature
shots (`.creatureProjectile`), and the blasts that reach the character's body.
Only blasts the previous creature step queued count: each explosion event of
this tick that matches a queued blast's centre, radius and power deals
min(45, 6 × radius) HP (`.explosion`), so painted blasts and the Explosion
brush never hurt the streamed player. `StreamedRun.advance` runs the
character move, the world step, this lifecycle, then bite, blast and shot
damage, then material contact, landing and the sanctuary heal. When the character dies on that
tick, the writes the creature step queued are discarded, so the remains of a
creature killed on the player's death tick are lost.

**Edge pop-in.** A chunk is populated when it enters the simulated region, so
a planned creature appears 4 or more chunks (256 cells) from the focus chunk,
often inside the 427-cell view, and a creature carried out of the region
vanishes the same way.

**Restore.** `StreamedRun(restoring:)` starts with no creature and with the
saved killed record in its saved order ([save format](save-format.md)). The
first step populates every eligible chunk from the plan under the rules above,
so a spawn killed before the save stays absent, on that step and whenever its
chunk is populated again, and a full record forgets the same kill next as the
uninterrupted run would. A creature alive at the save returns from the plan at
full health. That first population pass also
skips a spawn whose planned body has `creatureSafeDistance` = 50 or fewer
empty cells to the player's body (`StartExclusion.gap`), so that no creature
appears beside her. A skipped spawn is not a kill: its chunk counts as
populated, it takes no id and no territory place, and it returns when its
chunk leaves the simulated region and re-enters. Only the first pass needs the
rule, because a decoded save has the whole simulated region resident: later
passes populate chunks at the region's edge. The promise is for a player who
stands still. Creatures outside the radius may walk into it, and she may walk
to them. A fresh run never skips: its plan already keeps the distance from
every start.

Accepted limits of a load: a killed split parent stays dead, so its children
still alive at the save are gone with the gold they would have dropped; after
512 later kills the oldest kill is forgotten and its creature can return, as in
a run that was never saved; and an entry names a chunk and a plan index, not a
creature, so a change of the spawn plan that keeps the terrain version can make
an old entry suppress a different creature.

**Determinism.** Population order is (chunk y, chunk x, plan index), creatures
step in id order, ids are monotonic and the step draws no random numbers; the
creature pass runs single-threaded after the world step, so it does not depend
on the worker count. `appendCreatureDigest` folds the population (creatures,
next id, identities, killed record, death ticks, queued blasts, territory
memberships with each member's patrol step) into `StreamedRun.stateDigest`
and the streamed sandbox fingerprint.

**Budget.** Assuming creatures get 1,000 µs of the 8 ms tick, the bound of
162 creatures leaves about 6.2 µs per creature per tick (an estimate). Both
streaming benchmarks time the creature step inside the tick. The figures below
are from the local Mac under other agents' load (not iPhone evidence), one run
each with creatures, measured with narrower creature rosters than the current
ones, so the live-creature counts and tick times do not describe the current
rosters; both benchmarks pass and meet at most 11 live creatures and
945 of 3,328 acting cells. `--streaming` (1-minute load average 5.52) measures
tick P95 1,110 µs and P99 1,498 µs, inside the 8 ms budget, with memory growing
37 MiB (limit 128). `--streaming-priority` measures tick P95/P99 2,815/8,305 µs
with background pre-generation on (cache hit rate 28.8%, load average 6.35) and
3,180/12,472 µs with it off (14.08); both P99 are above the budget. Wall time
and hit rate vary run to run and the cause is not isolated.

Populating a chunk reads its plan from the world, which keeps each resident
chunk's plan until the chunk is evicted. A chunk installed from the
[pre-generation cache](#background-pre-generation) brings the plan its worker
made from the same terrain window as its content, so populating it generates
nothing on the tick thread. Any other chunk generates its plan window
(`creatureSpawns(in:)`) on the tick thread the first time it is populated, so
a tick that brings several such chunks into the simulated region pays that
generation once per chunk.

### Territories

`TerritoryGenerator` (`World/TerritoryGenerator.swift`) gives a simulation
chunk at most one territory as a pure function of (run seed, chunk). It reads
no terrain, draws nothing from the simulation RNG and does not depend on query
order. A territory (`TerritoryComponent`) is a square of chunks of radius 1
(3 × 3 chunks) with 4 to 8 waypoints.

**Layout.** The chunk grid is cut into tiles of 4 × 4 chunks, tile =
floor(chunk / 4) on each axis. A tile holds at most one territory, whose square
lies inside the tile, so squares never overlap. The tile's SplitMix64 stream is
seeded by a hash of the seed, salt 25 (`territorySalt`) and the tile's x and y.

1. The first draw places the center at local offset 1 or 2 on each axis (the
   low and high 32 bits, modulo 2).
2. A tile whose square leaves `worldChunks`, or whose cells touch the spawn pad
   room (with its floor row) or a sanctuary room's `outer`, has no territory.
   There is no reroll. A chunk outside `worldChunks` has none.
3. The second draw picks the waypoint count, 4 to 8.
4. Each further draw is one waypoint, a cell of the 192 × 192-cell square (x =
   the draw modulo 192, y = the draw's high 32 bits modulo 192). Waypoints are
   not guaranteed walkable.

**Membership.** A planned creature joins the territory that holds its spawn
chunk when it spawns, if the territory lists fewer than `maxTerritoryMembers` =
4. Membership is decided only then, in population order (chunk y, chunk x, plan
index). A creature over the cap stays unassigned for life, even after a place
frees up. A member that wanders out of its plan chunk but stays simulated keeps
its membership and its place, and repopulating that chunk never lists or counts
it twice. Split children, called minions and identity-less spawns are
unassigned. Eviction, or
removal after the death pose, drops membership; a creature in its death pose
still holds its place. A restored run rebuilds memberships as it repopulates,
so they may differ from those before the save.

**Defense.** A member chases while the player character's center cell is inside
its territory's `cells`, edges included: an idle or wandering member starts the
chase at any distance, and a chasing one does not give up there. Outside, the
species' detection and lose-interest radii and the 60-tick give-up apply.
Attack triggers keep their radius gates, so a ranged member chasing from beyond
its detection radius does not wind up. Turrets never chase. Unassigned
creatures ignore territories.

**Patrol.** A member walks its territory's waypoints while the player is far
away. A creature patrols on a tick when it is alive, in `.wander`, a member of
a territory with at least one waypoint, a moving ground walker (hoppers,
burrowers, flyers and turrets never patrol) and the Chebyshev distance between
its center and the character's center is more than `patrolMinPlayerDistance`
= 128 cells (2 chunks; exactly 128 does not patrol). Its target is
`waypoints[(id % count + patrolStep) % count]`: array order, wrapping, each
member starting at its own index. `patrolStep` counts the waypoints passed.

On a movement tick (`phase % moveInterval == 0`, not movement-blocked) a
patrolling member sets its direction to the sign of the target's x minus its
center x (unchanged when equal) before the ground walker stepper moves it, so
the existing idle 120 / wander 300 tick cycle and the stepper's rules are
unchanged: it moves one column on its row when it can stand there, and a wall
or a ledge, or a step that would climb or drop a row, blocks it. It patrols in
the wander part of the cycle. Arrival is horizontal only: a member whose center column lies within 1
column of the target column has passed it, whatever the heights, and takes
the next waypoint on that movement tick (a waypoint inside rock counts as
reached when the columns match). A movement tick whose step leaves the position
unchanged also takes the next waypoint, so a blocked member skips a target it
cannot reach; at most one waypoint is taken per movement tick. A member whose
remaining waypoints all lie past one obstacle presses against it while it
cycles through the targets, or paces inside a pocket; it never stops moving on
a target.

Patrol is steering inside `.wander`, not a state: within 128 cells the member
wanders as an unassigned creature does and keeps its `patrolStep`; beyond 128
again, or when a chase ends back in `.wander`, it resumes the stored target.
There is no hysteresis, so a player standing at the 128 boundary toggles it.
Chase, attack and fleeing are not patrol states, and a player inside the
territory makes the member chase at any distance, so it never patrols. The path
follower is not used: it runs only in Cave Run, where there are no territories.
A streamed run searches no paths, so the per-tick search cap
(`Pathfinder.defaultMaxSearchNodesPerTick`, default 250) applies only to Cave
Run; `StreamedTerritoryPatrolRunTests.testStreamedTerritoryBehaviorUsesNoPathing`
pins that no creature holds a path goal or a path through a patrol, a chase
inside the territory and the give-up after it.
`patrolStep` is session-only: it is not saved, compared by `Creature`
equality or hashed by the Cave Run digest, and restarts at 0 after a restore or
eviction.

`appendCreatureDigest` folds each membership (member id, territory center,
radius, then the member's patrol step, in ascending id); waypoints follow from
(seed, center) and are left out.

## Determinism

Streaming draws no random numbers, plans are sorted, and every unordered set
feeds a sort or an order-independent loop. The creature spawn plan draws only
from streams hashed from (seed, chunk, slot) (see [Creatures](#creatures)).
A streamed run is reproducible for
a given seed, install budget, call sequence (focus, recenter, commands,
projectiles, explosions) and build, and invariant across worker counts. It
is not invariant across install budgets or recenter timing: residency decides
what is simulated, so the digest depends on it.
[Background pre-generation](#background-pre-generation) changes neither a
result nor a digest. `StreamedWorldReplayTests`
compares two workers-1 runs and runs on 2 and 4 workers every tick, and pins
a final digest (`GoldenDigests`: terrain version 8, radii 6/8/4, cap 4, phased
schedule, workers-independent, digest v24).

A priority run is reproducible for a given seed, sequence of
(call, focus, visible range, priority map), commands and build; its digest
depends on the viewport sequence and not only on the seed, and the plan draws
no random numbers (map iteration feeds a total-order sort, evictions are
sorted). `StreamedWorldPriorityReplayTests` pins a second final digest
(`GoldenDigests`: terrain version 8, load and keep gaps 4/5, priority cap 8,
simulated radius 4, view 427 × 240 through `GamePresentation`
`FixtureViewport` and `ViewportTracker`, phased schedule, workers-independent,
digest v24), and compares worker counts like `StreamedWorldReplayTests`. That
golden depends on the tracker's bands; `testTrackerBandsMatchPriorityGaps`
pins them, so a band change fails that test first.

## Budget

**Acting-cell budget.** Tick cost is dominated by acting cells in the
simulated region: they draw random numbers every tick and never let their
chunk sleep. `StreamedWorld.maxActingCellsInSimulatedRegion` is the budget,
derived on the phased schedule the streamed world runs on, at the host worker
count (`SimBenchmark --phased`, WORKERS=2, median of 5 runs), as
`min(16,384, ⌊5,000 µs / c_cell⌋)` rounded down to a multiple of 256, where
c_cell is the largest p95 tick time per acting cell over the cave scenes
(an upper bound that charges all tick cost to acting cells) and 5,000 µs is
the material-pass share of the 8 ms tick (2,000 µs for streaming steps and
1,000 µs for bookkeeping and headroom). On the development Mac (Apple M3, 8
cores, macOS 27.2.1, 1-minute load average 5.6 to 24 across the runs, host
wall-clock), the governing scene is `idle_cave`: p95 448 µs over 309 acting
cells, so c_cell is 1.45 µs (`cave_run_512x256` gives 1.39 µs: p95 1,629 µs
over 1,168 acting cells). ⌊5,000 / 1.45⌋ = 3,448, and the budget is **3,328**
acting cells. These are not iPhone figures, and the tick bound itself is
judged in retired instructions; the five p95 samples of a scene vary 3 to 4
times under that load, and the largest sample would give a budget of 1,536.
The generator keeps every 9 × 9-chunk region that
`StreamedWorldContentBudgetTests` samples (6 per band, one case per band) within
3/4 of the budget, 2,496 cells, after multiplying its generated acting cells by
the band's charged reaction factor.
A band's charged factor is the larger of its path `FACTOR` from
`SimBenchmark --streaming` (moving camera path, phased, WORKERS=2) or the higher
growth of its densest regions, and its dwell `FACTOR` (camera held still), where the band
still fits the budget at its dwell factor; a band that does not keeps its path
factor and is named by a planning goal. The figures are from a release build on
terrain version 4:

| Band | Biome | `SAMPLE_TICKS` | `GENERATED_PEAK` | `LIVE_PEAK` | `FACTOR` | Dwell `FOCUS` | `DWELL_TICKS` | Dwell `GENERATED` | Dwell `LIVE_PEAK` | Dwell `FACTOR` | Charged | Status |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 0 | Mossy Surface | 448 | 945 | 945 | 1 | 1150,-2387 | 3,600 | 1,013 | 1,013 | 1 | 1 | measured |
| 1 | Collapsed Mine | 400 | 106 | 315 | 3 | 574,-6256 | 3,600 | 123 | 213 | 2 | 6 | densest regions |
| 2 | Coal Works | 400 | 594 | 594 | 1 | 5758,-10574 | 3,600 | 916 | 916 | 1 | 1 | measured |
| 3 | Flooded Galleries | 400 | 734 | 734 | 1 | 9214,-14328 | 3,600 | 913 | 913 | 1 | 1 | measured |
| 4 | Frozen Vault | 400 | 756 | 756 | 1 | 14974,-19045 | 3,600 | 786 | 786 | 1 | 1 | measured |
| 5 | Fungal Hollow | 400 | 804 | 804 | 1 | 574,-22407 | 3,600 | 644 | 644 | 1 | 1 | measured |
| 6 | Ember Shafts | 400 | 352 | 582 | 2 | 7486,-26776 | 3,600 | 261 | 332 | 2 | 5 | densest regions |
| 7 | Crystal Lab | 3,442 | 535 | 512 | 1 | 14974,-30818 | 3,600 | 714 | 1,269 | 2 | 2 | densest regions |

Status `measured` means the charged factor is the path factor and the dwell
factor does not exceed it, `densest regions` that the growth of the band's
densest regions is charged, `dwell` that the charged factor comes from the dwell, and
`over budget at dwell (<planning id>)` (planning ids of the form
`streamed-band-<n>-dwell-budget-shortfall`) that the band's sampled maximum
times its dwell factor exceeds 2,496. No band is over budget at its dwell
factor.

The test samples the day's world, so the limit has to hold in any world. Over 60
worlds and 40 regions per band in each, the densest regions of the bands whose
acting cells multiply were:

| Band | Densest region, generated | Highest growth of the densest regions | Highest live count | Charged | Generated × charged |
| --- | --- | --- | --- | --- | --- |
| 1 | 234 | 5.28 | 744 | 6 | 1,404 |
| 6 | 430 | 4.93 | 1,804 | 5 | 2,150 |
| 7 | 1,007 | 1.72 | 1,273 | 2 | 2,014 |

Growth is the live peak over 1,200 ticks divided by the generated count, the
highest of three runs per region: untouched, with every pocket opened, and with
every pocket opened and lit. The live count of each run stays under 2,496 too.

Lava sets fire to every empty neighbor each turn and cools only over about
120,000 processed turns, so its live acting cells can outgrow the generated
count. Bands 1 and 6 (lava primary) measure 3 and 2 on the descent and 2 each
in their densest dwell window. How far they grow depends on the open cells
around each pocket, so they are charged the growth of their densest regions, 6
and 5, and have the highest thresholds (`pocketAbove` 61,500 and 60,750) to fit. Band 7 grows because magic liquid turns
its own rock walls into acting products: held still it peaks at tick 2 (1,269
live from 714 generated) and falls back to 432 by tick 3,599. A small pocket has
more surface per cell and can grow more (generated 12, live 108 for lava;
generated 49, live 108 for magic liquid), but from counts far below the limit.
The live
count includes chunks the tick's streaming step has just installed, which have
not been ticked yet.

**Dwell.** Each band's dwell is measured on a fresh `StreamedWorld` per band
(no creatures, no installs after the recenter): the world recenters on the
band's focus, then advances 3,600 ticks (one minute at 60 ticks a second) with
the focus held constant, reading the region's live acting cells after every
tick against the generator's count over the region's resident chunks before the
first tick. The focus rule picks the densest of 28 candidate windows: whole
576-cell shifts (one simulated region, so windows are disjoint) from -15 to 12
of the band's gallery start, at 8 cells below the gallery's center row there,
by the generator's acting-cell count over the 9 × 9-chunk region around the
focus; ties go to the smaller shift in magnitude (the gallery start,
then -1, 1, -2, 2 and so on). No
`PEAK_TICK` is later than 32, so a dwell of 3,600 ticks, the shortest the
benchmark accepts, holds every band's live peak. The dwell `FACTOR` is the ratio
in the densest of the 28 fixed windows, not a bound over every pocket of the
band. The charged factors are hand-copied into `StreamedWorldContentBudgetTests`
(`pathFactor`, `dwellFactor`), which no test links to the probe: re-measure them
when the generator, the materials or the probe change, and copy any that rose.
The path's acting-cell peak is 945 of the 3,328
(margin 2,383), in band 0, and the highest dwell peak is band 7's 1,269;
`SimBenchmark --streaming` fails a run whose acting-cell peak, or any dwell's
live peak, exceeds the budget.

**Measured.** See the streamed-world row of the PLAN.md baselines.

## SimBenchmark `--streaming`

`.build/release/SimBenchmark --streaming [--screenshots <dir>]` (exclusive of
the other modes) drives the world with seed `0x5717EA3D00000001` along a
scripted path: a descent along the guide corridor from the top row to the
bottom row in steps of 8 (4,096 ticks), a climb to y = -32,256, a move to the
left edge, and a full-width traverse to x = 16,383 (2,048 ticks). The world
runs with [pre-generation](#background-pre-generation) off, so every install
on the path is generated on the tick. Each timed
tick is `advance(focus:)` (streaming step plus `Simulation.advance`) followed
by the [creature](#creatures) step of a `StreamedCreatures` against a character
standing at the focus (`stepCreatures: true`); the snapshot is timed separately as the publish proxy; chunk generation is
re-timed per generated chunk after the run, as the fastest of three
generations, so the generation figures measure generation rather than the
scheduling noise of a loaded machine (tick times include generation as it
ran). Both streaming benchmarks run the phased
schedule at the host worker count (2 with 2 or more active cores, else 1),
printed as `WORKERS`. It prints:

```text
STREAMING_WORLD WIDTH=16384 HEIGHT=32768 SIM_CHUNK_SLOTS=131072 SEED=<hex> CAMERA_SPEED=8 INSTALL_CAP=4 WANTED_RADIUS=6 KEEP_RADIUS=8 SIMULATED_RADIUS=4 WORKERS=<n>
STREAMING_FILL CHUNKS=<n> MS=<ms>
STREAMING_TICKS TOTAL=<n> DESCENT=<n> TRAVERSE=<n> P50_TICK_US=<us> P95_TICK_US=<us> P99_TICK_US=<us> MAX_TICK_US=<us>
STREAMING_TICK_WORK P50_INSTRUCTIONS=<n> P95_INSTRUCTIONS=<n> MAX_INSTRUCTIONS=<n> P95_REFERENCE_US=<us> BUDGET_US=8000 BOUND_INSTRUCTIONS=<n> REFERENCE_INSTRUCTIONS_PER_CPU_US=<n> MEASURED_INSTRUCTIONS_PER_CPU_US=<x.x|none> WINDOW_INSTRUCTIONS=<n> SPAN_INSTRUCTIONS=<n> BOUND=ASSERTED|SKIPPED_DEBUG COUNTER=OK|UNAVAILABLE [REASON=<text>]
STREAMING_DESCENT FIRST10PCT_P95_TICK_US=<us> LAST10PCT_P95_TICK_US=<us>
STREAMING_PUBLISH_PROXY P50_US=<us> P95_US=<us>
STREAMING_GENERATION CHUNKS=<n> P50_US=<us> P95_US=<us> MAX_US=<us>
STREAMING_PEAKS GEN_CHUNKS=<n>/16 SIM_CHUNKS=<n>/1024 ALLOCATED_CHUNKS=<n>/1024 RESIDENT_CELLS=<n>/4194304 ACTING_CELLS=<peak>/<budget> ACTING_CELLS_P95=<n>
STREAMING_CREATURES PEAK_LIVE=<n>/162 TICKS_WITH_CREATURES=<n> KILLED=<n>
STREAMING_MEMORY RSS_AFTER_FILL_MIB=<n> RSS_END_MIB=<n> GROWTH_MIB=<n> LIMIT_MIB=128
STREAMING_LOAD LOADAVG_1M=<x> LOADAVG_5M=<x> LOADAVG_15M=<x>
STREAMING_SCREENSHOT LABEL=<band0..band7|e|d> CENTER=<x>,<y> DEPTH=<d> MATERIALS=<distinct incl. empty> CROSSES_512=<none|x|y|xy> PATH=<abs path|none>
STREAMING_GROWTH BAND=<b> SAMPLE_TICKS=<n> GENERATED_PEAK=<n> LIVE_PEAK=<n> RATIO=<x.xxx|none> FACTOR=<n|none>
STREAMING_GROWTH_PEAK TICK=<i> FOCUS=<x>,<y> BAND=<b|none> DEPTHS=<shallowest>...<deepest> LIVE=<n> GENERATED=<n>
STREAMING_DWELL BAND=<b> FOCUS=<x>,<y> DWELL_TICKS=<n> GENERATED=<n> LIVE_PEAK=<n> LIVE_END=<n> PEAK_TICK=<i> RATIO=<x.xxx|none> FACTOR=<n|none>
STREAMING_DWELL BAND=<b> none
STREAMING_RESULT PASS|FAIL [REASONS=<comma list>]
```

One `STREAMING_GROWTH` line per band 0 to 7 measures reaction growth. A tick
is a band's sample tick when its simulated region lies wholly inside that
band's nominal depth (`StreamedWorldGenerator.nominalDepths(band:)`).
`LIVE_PEAK` is the greatest acting-cell count of the region after a sample
tick's `advance`; `GENERATED_PEAK` is the greatest count the generator gives
for the same region on the same ticks, over resident chunks only (chunks
installed by that tick's streaming step are counted on both sides, though they
have not been ticked yet). `RATIO` is `LIVE_PEAK / GENERATED_PEAK` rounded up
to thousandths and `FACTOR` its ceiling; both print `none` when the band has
no sample tick or a zero generated peak. The two peaks may come from
different ticks. `STREAMING_GROWTH_PEAK` names the first tick of the run's
greatest live count, the band its region lies in (`none` when it straddles a
boundary), the region's depths, and the live and generated counts at that
tick.

One `STREAMING_DWELL` line per band 0 to 7 follows the growth lines
(`STREAMING_DWELL BAND=<b> none` when a band has no dwell). `FOCUS` is the
constant focus the [dwell](#budget) holds, `DWELL_TICKS` the ticks
advanced, `GENERATED` the generator's acting cells over the resident chunks of
the simulated region before the first tick, `LIVE_PEAK` the greatest live count
of that region after any tick and `LIVE_END` the count after the last,
`PEAK_TICK` the zero-based first tick that reached `LIVE_PEAK`. `RATIO` is
`LIVE_PEAK / GENERATED` rounded up to thousandths and `FACTOR` its ceiling;
both print `none` for an unmeasured dwell (its region left the band's nominal
depth or moved, it ran fewer than 3,600 ticks, or `GENERATED` is 0). The dwells
run after every path measurement, so no path figure, `RSS_END_MIB` or the memory
verdict includes them.

`TOTAL` counts every tick, including the climb and the move to the left edge;
`DESCENT` and `TRAVERSE` count the two sweeps. In both streaming benchmarks
`PEAK_LIVE` is the most creatures alive after one tick, `TICKS_WITH_CREATURES`
the ticks with at least one alive and `KILLED` the distinct creatures seen
dead (each stays listed through its 6-tick death pose). The `FIRST10PCT_` and
`LAST10PCT_` values are the p95 over the first and last 410 descent ticks.
The run exits 1 with a reason on any of: a p95 tick above the
[tick-work](#tick-work) bound (`P95`), no usable instruction counter
(`INSTRUCTIONS_UNAVAILABLE`), generation p95 above 500 µs (`GENERATION_P95`), a residency ceiling exceeded
(`CEILING`), an acting-cell peak above the budget (`ACTING_CEILING`), no live
creature on any tick (`NO_CREATURES`), more live creatures than 162
(`CREATURE_CEILING`), RSS growth above 128 MiB after the fill (`MEMORY`), a
capture point not reached or,
with a directory, not written (`SCREENSHOT_MISSING`), no capture with at
least 3 materials (`MATERIAL_VARIETY`), or a band without a sample tick or
with a zero generated peak (`GROWTH_UNMEASURED`), a dwell missing for a band,
whose region is not a full 9 × 9 chunks inside the band's nominal depth or moved
during the dwell, that ran fewer than 3,600 ticks or whose `GENERATED` is 0
(`DWELL_UNMEASURED`), or a dwell whose `LIVE_PEAK` is above 3,328
(`DWELL_ACTING_CEILING`). The slow tier (`scripts/checks.sh --full`) runs this
benchmark, so either dwell reason fails the merge gate.

Screenshots are 427 × 267-cell views (854 × 534 pixels) of the live resident
snapshot through `FixturePixels.rgba` and `PNGWriter`, written as
`<dir>/<label>.png`:

Captures are taken in the order band0 to band7, e, d (the traverse runs left
to right):

| Label | Capture point |
| --- | --- |
| `band0`...`band7` | descent, inside the band's nominal depths shrunk by 288 rows at both ends: the first tick whose view has at least 3 materials (empty included), else the window's last tick |
| e | traverse at x = 8,192, y = -32,256, a generation-chunk corner (`CROSSES_512=xy`) |
| d | traverse at x = 16,000, y = -32,256 |

Times, RSS and load are local measurements of the development Mac, not
iPhone results.

### Tick work

Both streaming benchmarks judge the 8 ms tick budget (`P95`) in instructions
retired, not in wall-clock time, because wall time grows with whatever else
the machine runs while the work does not. Each timed tick is bracketed by two
reads of the whole process's counters (`proc_pid_rusage`, `RUSAGE_INFO_V6`):
the instructions retired and the CPU time of every thread, so worker steps and
pre-generation threads count toward the tick they run in. The bound is
`BOUND_INSTRUCTIONS` = `BUDGET_US` × `REFERENCE_INSTRUCTIONS_PER_CPU_US`, the
reference rate calibrated on the host and toolchain named at
`TickWork.referenceInstructionsPerCPUMicrosecond`; it is not 8 ms on every
host. `P95_REFERENCE_US` is the p95 tick's instructions in reference
microseconds. `MEASURED_INSTRUCTIONS_PER_CPU_US` is this run's rate over the
tick windows (`none` without CPU time). `WINDOW_INSTRUCTIONS` sums the tick
windows and `SPAN_INSTRUCTIONS` runs from the first tick's opening read to the
last tick's closing read, so their difference is the work between ticks.

Only release builds assert the bound (`BOUND=ASSERTED`); debug builds print
`BOUND=SKIPPED_DEBUG` and never fail `P95`. A counter read that fails, goes
backwards or reports no instructions makes the run fail with
`INSTRUCTIONS_UNAVAILABLE` and prints `COUNTER=UNAVAILABLE REASON=<text>`:
there is no wall-clock fallback. Instruction counts do not see waits, lock
contention or memory stalls, so the wall-clock tick lines stay printed for
information, and on-device frame time remains the timing evidence.
