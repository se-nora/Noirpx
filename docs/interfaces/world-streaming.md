# World streaming

`StreamedWorld` is a finite 16,384 × 32,768-cell world (536,870,912 cells,
about 61% of Noita's base map) whose terrain comes from a stateless generator
and whose cells exist in memory only inside a bounded window around a focus
cell. Chunks near the focus are generated first and simulated; far chunks are
not simulated, and far chunks nobody wrote to are dropped and regenerate on
return. It lives in `SimulationCore` (`Session/StreamedWorld.swift`) and is
driven headless by `SimBenchmark --streaming`; the app does not run it yet
(`world-streaming-host-integration`).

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
`simulationChunkContent(at:)` returns one 64 × 64 chunk with each material's
initial thermal state and zero motion.

Layers, in priority order per cell:

1. **Border:** rock within 8 cells of any world edge.
2. **Carved paths (empty):** a 97 × 64 spawn room at the top; a 25-cell-wide
   guide corridor from depth 8 to the bottom, meandering ±640 cells around
   x = 8,192 (`corridorCenterX(atY:)`, at most about 0.94 cells per row, so a
   5 × 9 character always fits); and one 25-cell-tall gallery across the full
   interior width in each band (`galleryCenterY(band:atX:)`, which returns a
   cell y).
3. **Depth bands:** four bands with boundaries near depths 8,448, 16,640 and
   24,832, wobbling ±192 cells.
4. **Caverns:** a cell is open where its density falls below the band's
   threshold. Density weighs three noise octaves 2:4:2 (lattices 256 × 128,
   64 × 32 and 16 × 8 cells); the medium octave carries half the weight, so
   every 512 × 512 generation chunk keeps an open fraction near the band's
   average instead of swinging with the coarse caverns alone.
5. **Pockets:** rock more than 24 cells from every carved path becomes the
   band's pocket material where pocket noise is above the band's threshold:
   sand (band 0), water or sand (band 1), ice or water (band 2), lava (band 3).
6. Rock otherwise.

| Band | Depth (nominal) | Cavern threshold `openBelow` | Pocket threshold `pocketAbove` | Pocket material |
| --- | --- | --- | --- | --- |
| 0 | 0 to 8,447 | 29,500 | 62,000 | sand |
| 1 | to 16,639 | 30,500 | 61,500 | water or sand |
| 2 | to 24,831 | 28,500 | 62,500 | ice or water |
| 3 | to the bottom | 29,500 | 62,750 | lava |

Pocket cells are the only cells the generator produces that act every tick
(empty and rock never act), so `pocketAbove` sets the streamed world's tick
cost. It is sized against the acting-cell budget below.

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
| `visibleRadius` | 4 | a 509 × 509-cell view around the focus lies inside it |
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

**No edge wake on install.** Under the scan schedule an acting chunk scans
every occupied cell whatever its dirty rect, a non-acting chunk holds only
cells that never move, the end of every tick wakes sleeping acting chunks, and
material cannot target chunks outside the active region. Waking an installed
chunk's neighbors would change nothing, so installs do not do it;
`testRestingSandAboveNewlyActiveChunkFallsWithoutNeighbourWake` pins the
behavior.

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
the tick budget) and is rejected (`commandsPending`) while material commands
or queued explosions are pending; these are the only queued writes it
rejects. An in-flight projectile is an entity: after a jump its writes to cells
that are no longer resident are dropped like any write outside residency.

Writers go through the world and require a resident cell
(`positionNotResident`): `enqueue` (only for the next tick,
`commandTickNotNext`), `spawnProjectile` (origin), and the internal
`excavateSand` and `queueExplosion`.

**Visibility.** At the declared speed and cap every chunk within
`visibleRadius` is resident on every tick, so the simulated region is always
resident and no visible chunk is missing. With chunk side 64, speed v = 8, cap
K = 4, wanted radius R = 6 and keep radius 8: the focus chunk moves at most
one chunk per tick; a run of steps that leaves a wanted chunk missing lasts at
most 6 steps (over 7 such steps the focus stays within two adjacent chunk
coordinates per axis, so at most 27 wanted chunks can be new while 7 steps
install 28); a chunk becomes wanted at distance 6 and needs at least 65 cells,
9 ticks, to reach distance 4. A 509-cell view spans at most ±4 chunks. The
proof must be redone when a constant changes: 4R + 3 < K (⌊63 / v⌋ + 1),
⌈65 / v⌉ greater than the longest backlog run, `visibleRadius` ≤ R - 2 and
`keepRadius` ≥ R + 1. Installs land outside the region of the tick just run;
an installed chunk can be at distance 4 from the new focus and simulated on
the next tick, which is safe because acting chunks are always fully scanned.

**Ceilings.** Resident chunks stay within distance 8: at most 17 × 17 = 289
simulation chunks (1,183,744 cells), spanning at most 3 × 3 generation chunks.
`ceilingExceeded` is therefore unreachable with the shipped constants; tests
reach it through lowered internal ceilings.

## Modified chunks

A chunk is externally written when any writer outside the material pass
changes it: commands (paint, spells), dig (`excavateSand`), thermal writes,
explosions, projectile footprints, debris deposits and rigid-body sand
displacement. The flag is set at the simulation's single dirty-marking point
whenever the material pass is not running, so a new writer is covered without
listing it. Material-pass changes (falling, flowing, reactions) never set it.

On eviction an externally written chunk moves to `ModifiedChunkStore` (in
memory, unbounded; disk persistence is `world-streaming-modified-chunk-persistence`);
an emptied one is stored as all-empty content. Stored content is normalized:
empty cells carry no thermal or motion state. The simulation's writers already
keep empty cells clear, so normalization is defensive. On return a stored
chunk moves out of the store and installs flagged, restoring cells, thermal
state and motion exactly. Every other evicted chunk is dropped and
regenerates: material moved only by the simulation (sand that settled, a
pocket that drained) reverts, and mass that physics moved into such a chunk is
lost. Both are accepted inconsistencies of a big world.

## Determinism

Streaming draws no random numbers, plans are sorted, and every unordered set
feeds a sort or an order-independent loop. A streamed run is reproducible for
a given seed, install budget, call sequence (focus, recenter, commands,
projectiles, explosions) and build. It is not invariant across install budgets
or recenter timing: residency decides what is simulated, so the digest depends
on it. `StreamedWorldReplayTests` pins a final digest
(`GoldenDigests`: generator v1, radii 6/8/4, cap 4, scan schedule, digest v20).

## Budget

**Acting-cell budget.** Tick cost is dominated by acting cells in the
simulated region: they draw random numbers every tick and never let their
chunk sleep. `StreamedWorld.maxActingCellsInSimulatedRegion` is the budget,
derived from the default SimBenchmark scenes as
`min(16,384, ⌊5,000 µs / c_cell⌋)` rounded down to a multiple of 256, where
c_cell is the largest p95 tick time per acting cell over the cave scenes
(an upper bound that charges all tick cost to acting cells) and 5,000 µs is
the material-pass share of the 8 ms tick (2,000 µs for streaming steps and
1,000 µs for bookkeeping and headroom). On the development Mac c_cell is
14.1 µs (`cave_run_512x256`: p95 16,296 µs over 1,159 acting cells), so
⌊5,000 / 14.1⌋ = 355 and the budget is **256** acting cells. The generator
keeps every sampled 9 × 9-chunk region within 3/4 of it, 192 cells, counting
lava twice: lava sets fire to every empty neighbor and does not cool on a
realistic timescale (it stays molten, rules 16), which at most doubles its
acting cells once simulated (`StreamedWorldContentBudgetTests`; the
`--streaming` path peaks at 225 of the 256). Along the `--streaming` path the shipped
thresholds give at most 138, 138, 38 and 75 generated acting cells per
simulated region in bands 0 to 3, and `SimBenchmark --streaming` fails a run
whose acting-cell peak exceeds the budget.

**Measured.** See the streamed-world row of the PLAN.md baselines.

## SimBenchmark `--streaming`

`.build/release/SimBenchmark --streaming [--screenshots <dir>]` (exclusive of
the other modes) drives the world with seed `0x5717EA3D00000001` along a
scripted path: a descent along the guide corridor from the top row to the
bottom row in steps of 8 (4,096 ticks), a climb to y = -32,256, a move to the
left edge, and a full-width traverse to x = 16,383 (2,048 ticks). Each timed
tick is `advance(focus:)` (streaming step plus `Simulation.advance`); the
snapshot is timed separately as the publish proxy; chunk generation is
re-timed per generated chunk after the run, as the fastest of three
generations, so the generation figures measure generation rather than the
scheduling noise of a loaded machine (tick times include generation as it
ran). It prints:

```text
STREAMING_WORLD WIDTH=16384 HEIGHT=32768 SIM_CHUNK_SLOTS=131072 SEED=<hex> CAMERA_SPEED=8 INSTALL_CAP=4 WANTED_RADIUS=6 KEEP_RADIUS=8 SIMULATED_RADIUS=4
STREAMING_FILL CHUNKS=<n> MS=<ms>
STREAMING_TICKS TOTAL=<n> DESCENT=<n> TRAVERSE=<n> P50_TICK_US=<us> P95_TICK_US=<us> P99_TICK_US=<us> MAX_TICK_US=<us>
STREAMING_DESCENT FIRST10PCT_P95_TICK_US=<us> LAST10PCT_P95_TICK_US=<us>
STREAMING_PUBLISH_PROXY P50_US=<us> P95_US=<us>
STREAMING_GENERATION CHUNKS=<n> P50_US=<us> P95_US=<us> MAX_US=<us>
STREAMING_PEAKS GEN_CHUNKS=<n>/16 SIM_CHUNKS=<n>/1024 ALLOCATED_CHUNKS=<n>/1024 RESIDENT_CELLS=<n>/4194304 ACTING_CELLS=<peak>/<budget> ACTING_CELLS_P95=<n>
STREAMING_MEMORY RSS_AFTER_FILL_MIB=<n> RSS_END_MIB=<n> GROWTH_MIB=<n> LIMIT_MIB=128
STREAMING_LOAD LOADAVG_1M=<x> LOADAVG_5M=<x> LOADAVG_15M=<x>
STREAMING_SCREENSHOT LABEL=<a..f> CENTER=<x>,<y> DEPTH=<d> MATERIALS=<distinct incl. empty> CROSSES_512=<none|x|y|xy> PATH=<abs path|none>
STREAMING_RESULT PASS|FAIL [REASONS=<comma list>]
```

`TOTAL` counts every tick, including the climb and the move to the left edge;
`DESCENT` and `TRAVERSE` count the two sweeps. The `FIRST10PCT_` and
`LAST10PCT_` values are the p95 over the first and last 410 descent ticks.
The run exits 1 with a reason on any of: p95 tick above 8,000 µs (`P95`),
generation p95 above 500 µs (`GENERATION_P95`), a residency ceiling exceeded
(`CEILING`), an acting-cell peak above the budget (`ACTING_CEILING`), RSS
growth above 128 MiB after the fill (`MEMORY`), a capture point not reached or,
with a directory, not written (`SCREENSHOT_MISSING`), or no capture with at
least 3 materials (`MATERIAL_VARIETY`).

Screenshots are 509 × 318-cell views (1018 × 636 pixels) of the live resident
snapshot through `FixturePixels.rgba` and `PNGWriter`, written as
`<dir>/<label>.png`:

Captures are taken in the order a, b, f, c, e, d (the traverse runs left to
right):

| Label | Capture point |
| --- | --- |
| a | descent at depth 512 (x near 8,192) |
| b | first descent tick at depth ≥ 12,288 whose view has at least 3 materials (missing if none by depth 16,000) |
| f | descent at depth 20,480 |
| c | descent at depth 32,000 |
| d | traverse at x = 16,000, y = -32,256 |
| e | traverse at x = 8,192, y = -32,256, a generation-chunk corner (`CROSSES_512=xy`) |

Times, RSS and load are local measurements of the development Mac, not
iPhone results.
