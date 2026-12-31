# Core grid and commands

## Coordinates and storage

World coordinates are signed integer cells; x increases right and y increases
up. Valid coordinates are inclusive -1,000,000 through 1,000,000 on each axis.
Outside is an impassable boundary. Commands and snapshot lookups outside these
bounds throw `positionOutOfBounds`. The limit ensures neighbor and chunk
arithmetic is safe on supported Swift platforms; it is not a streaming policy.

Chunks are provisionally 64 by 64, row-major from local (0, 0), using floor
division and nonnegative local coordinates. Each chunk stores 4,096 `Material`
values; the simulation tracks each chunk's occupied-cell count
and removes it when the count reaches zero. Boundary chunks include empty padding outside
the world. The change from 16 to 64 increases the memory and scanning cost of
individual chunks; it has not been performance-tested on target devices. Chunk
size, layout, allocation and snapshot costs need measurement before being permanent.
The simulation also stores a row-major `ThermalCellState` value for every
cell in each allocated chunk: `Int16` temperature (1/16 °C relative to 20 °C)
and latent heat, `UInt16` burn elapsed age, fire elapsed age and steam
drag phase, a burning flag and a `UInt8` turn count, 12 bytes per cell. All of
them initially equal zero/false.
The eager sidecar increases allocated-chunk and snapshot memory; its cost has
not been measured.
Empty cells always have zero thermal state. Internal checked world accessors
`thermalState(at:)` and `setThermalState(_:at:)` reject out-of-bounds positions;
the setter returns false for empty cells and otherwise true. These writes
wake the cell's chunk and allocated neighboring chunks as material changes do.

Explicit material replacement resets thermal state to the material's start
state in the tile it lies in
(`MaterialBehavior.initialThermalState(ambient:)`) even when replacing a material
with itself. A write that names a thermal state stores exactly that state,
`.zero` included; naming none (nil) means the start state. Moving material carries its thermal state, including
both participants in liquid displacement; removing material clears it.
Deleting a chunk deletes its sidecar.
An ungated `Simulation` has no chunk or command-queue budget and no
recoverable out-of-memory API; Swift allocation failure is not caught. Callers
must bound their workloads, especially on iOS. Bounded residency exists only
for a residency-gated simulation, the one `StreamedWorld` owns
([world streaming](world-streaming.md)): it allocates chunks only at resident
positions, drops writes elsewhere, installs and removes whole chunks between
ticks, and rejects saving and loading.

Chunks inside `worldRect` live in a flat table of chunk references, and
chunks outside it in an overflow dictionary. A sparse index of the table's
allocated slots drives every loop that visits chunks each tick or snapshot
(snapshot and incremental-snapshot key collection, the material pass's
sources, the end-of-tick sleep pass). Each of
those loops either sorts its chunks by (y, x) afterwards or does not depend
on order, so results are identical to visiting the table in slot order, and
their cost follows the allocated chunks instead of the area of `worldRect`.

## Materials, commands, and tick rules

The enum raw identifiers are empty 0, solid 1, sand 2, water 3, fire 4,
pitch 5, and lamp oil 6. Former burning-stage identifiers 7...69 are rejected;
identifier 6 has been reused for oil, not migrated from the former stage format;
there is no automatic conversion or replay compatibility with the previous rules.
The typed API accepts only these cases; external decoding must reject unknown
identifiers. There is no material definition or persistence format yet.

`Simulation(seed:)` owns an initially empty world at completed tick zero.
`enqueue` accepts a material replacement for an explicit future tick, validates
it immediately, and throws for an out-of-bounds position or a tick already
completed. Commands for a tick are applied in enqueue order; the last write to
a position wins. Commands can be enqueued out of tick order. `advance()`
checks for tick overflow before mutation, consumes the next tick's commands,
then executes rules, and only then publishes the new tick. The host supplies
ticks; the core reads no clock or platform input.

`advance(activeChunks:, characterPosition:)` optionally restricts physics to an inclusive rectangular
chunk region; the default is unrestricted. Commands still apply everywhere. The optional `characterPosition` parameter supplies the character's cell position; it only ranks material-contact audio (closest events play first) and is not stored, digested, saved or replayed.
Frozen chunks retain their cells and consume no random draws. Movement and fire
reactions cannot cross into frozen chunks. When a chunk becomes active again it
updates normally without replaying missed ticks. Reproducibility requires the
same active region on each tick as well as the same seed and commands.

## Brush work

The paint tool queues whole strokes and blasts rather than one command per
cell, so a large brush neither floods the command queue nor loses cells to the
spell command budget.

```swift
// World/BrushShape.swift, World/BrushRow.swift
BrushShape.maxRadius == 128
BrushShape.halfWidth(radius: Int, dy: Int) -> Int?
BrushShape.strokeRows(from: CellPosition, to: CellPosition, radius: Int,
                      includeStart: Bool = true) -> [BrushRow]  // BrushRow: y, x range

// Session/PaintStroke.swift
PaintStroke(from:to:radius:material:clip: ChunkRegion? = nil, characterBody: CellRect? = nil)
simulation.hasPendingBrushWork: Bool
simulation.enqueuePaintStroke(_ stroke: PaintStroke, tick: UInt64) throws
simulation.enqueuePaintedBlast(center: CellPosition, radius: Int, tick: UInt64) throws -> Bool
```

- The footprint is the union of the disks `dx*dx + dy*dy < radius*radius`
  centred on the Bresenham line from `from` to `to`, so a fast drag leaves no
  gaps. `strokeRows` returns one range per row in ascending y, clipped to the
  coordinate bounds, and clamps the radius to 1...128. `includeStart: false`
  leaves out the disk on `from`.
- Both writers throw for a tick already completed or an out-of-bounds point,
  and trap on a radius outside 1...128.
- The strokes of a tick apply in enqueue order before that tick's commands, so
  a spell command wins on a shared cell. A stroke writes like a command (a
  cell repainted with its own material keeps its motion), skips cells outside
  `clip` when set, and skips `characterBody` when the material blocks the
  character. Consecutive strokes of a tick with the same material, radius,
  clip and character body are filled as one union of their rows, each cell
  written once; every cell ends with the material, thermal and motion state
  it would have if the strokes applied one by one.
- A tick holds at most one painted blast; a second `enqueuePaintedBlast` for it
  returns `false`. See [Explosions](materials-reactions.md#explosions).
- Brush work is transient input. It is applied once, is not saved, digested or
  replayed, and does not count toward `maxSpellCommandsPerTick`.

## Material pass schedule

`advance` runs one material pass. Chunks with work at the start of the tick
(acting cells or a dirty rectangle) are split into 32 × 32 tiles, coloured
`(tileX & 1) | ((tileY & 1) << 1)`, and run in four phases, one colour each.
Inside a phase the workers claim tiles with work through
`DispatchQueue.concurrentPerform`; one worker runs them inline on the calling
thread. Tiles of one colour are at least 32 cells apart, and a cell reads or
writes at most four cells away (steam and displaced liquids stop climbing at
four rows), so no two units of a phase touch the same cell. After each phase a
serial merge updates the chunk metadata (occupied and acting counts, dirty
rectangles, edge wake) and queues the units' explosions in unit order. A
missing neighbour chunk inside the active region is created only when a cell
lands in it, and frozen chunks are read-only. Commands, entity commands,
material throws, explosions, projectiles, debris, rigid bodies, flash and chunk
sleep run serially. [Material throws](debris-particles.md#material-throws) apply
after the commands and entity commands and before the material pass; the other
steps after entity commands follow the pass.

- **Schedule.** `Simulation(seed:worldRect:schedule:)` takes a
  `SimulationSchedule` that sets the worker count, and `schedule` reports it.
  The default is `.singleWorker` (one worker). `.phased(workers:)` accepts
  1...64 workers (`SimulationSchedule.maximumWorkerCount`) and throws
  `SimulationError.invalidWorkerCount(n)` for any other count;
  `phasedWorkerCount` returns the count. `StreamedWorld` and `StreamedRun` take
  `workers:` (default 1). The app host runs the host worker count (2 workers on
  machines with 2+ active cores, otherwise 1).
- **Randomness and digests.** A draw is keyed by the random state at the start
  of the tick, the tick, the cell and the draw's index within the cell, and the
  random state advances one step per tick. The worker count and the thread that
  ran a unit therefore cannot change a result: the same seed, commands and
  active regions publish the same digest after every tick for every worker
  count.
- **Verification.** `PhasedScheduleTests`, `PhasedScheduleBoundaryTests` and
  the replay-gate scenarios replayed under workers 1, 2 and 4, pinned in
  `GoldenDigests.phasedTable`, check it. Run them with
  `sh scripts/phased-replay-gate.sh <wt>`; with `--tsan` appended
  (`sh scripts/phased-replay-gate.sh <wt> --tsan`) they run under
  ThreadSanitizer in `.build/tsan`, together with `StreamedPregenerationTests`
  and `StartingRunCacheConcurrencyTests`.
- **When the TSan gate is required.** `sh scripts/checks.sh <wt> --full` runs
  it, which the loop does for `main` periodically. The merge gate, `--merge`,
  leaves it out, so run it by hand (`sh scripts/phased-replay-gate.sh
  <wt> --tsan`) before handing over any change that touches what units of one
  phase share across threads: `PhasedWorker.swift`, `PhasedChunkTable.swift`,
  `COWArray.swift`, the phased pass in `Simulation.swift` and
  `SimulationSchedule.swift`, any new mutable state a unit reads or writes
  during a phase, and any shared mutable state used by code that runs in the
  lighting pass's worker threads. The same holds for `StartingRunCache.swift`
  and `Simulation.detachStorage()`, whose runs move between threads. A TSan
  warning fails the gate even when every digest matches.
- **Session only.** The schedule is not part of snapshots, digests or saves,
  and `digestVersion`, the rules version and the save format do not depend on
  it. `loadCaveRun(from:)` and `loadRunSaveState(_:)` keep the schedule of the
  simulation they load into; `CaveRun.restore(from:schedule:)` takes one
  (default `.singleWorker`).
- **Phase-change counts.** `Simulation.phaseChangeCounts` (and
  `StreamedWorld.phaseChangeCounts`) counts, since the simulation was made or
  loaded, the applied actions that carried each `PhaseChangeKind`: `melted`
  (ice or permafrost to water), `frozen` (water to ice), `boiled` (water to steam
  by heat it took in through the heat exchange pass), `condensed` (steam to water), `hardened` (lava to
  stone without water) and `quenched` (water to steam at contact with lava,
  fire or a hot flammable cell). An action counts once: lava that boils water
  and hardens on the same turn is one `quenched`. Explosions and spell
  transmutation are not counted. The counts are a diagnostic, identical for
  every worker count, and not part of snapshots, digests or saves.
- **Heat exchange counts.** `Simulation.thermalExchangeCounts` (and
  `StreamedWorld.thermalExchangeCounts`) is the work of the heat exchange pass:
  tiles scanned and visited, exchanges between cells and with the surroundings,
  phase changes, and tile visits that hit the exchange or phase-change cap. Like the phase-change counts
  it is a diagnostic, identical for every worker count and stored nowhere.
- **Pass boundaries.** `Simulation.tickPassHook: ((TickPass) -> Void)?` (nil by
  default; `CaveRun.setTickPassHook(_:)` sets it on a run) lets a host measure a
  tick without a clock in the core. A call means the named pass has just ended:
  all time since the previous call, or since `advance` began, belongs to it. The
  material passes repeat per phase that has units, and their parts add up; a
  phase without units reports nothing. The hook runs on the thread that calls
  `advance`, never on a worker, must not touch the simulation and cannot throw.
  It is not saved, digested or published. A value copy shares the closure; a
  restored simulation has none, and entering a sanctuary drops it, as it does
  `audioPlayback`. A new pass adds a `TickPass` case and reports its end.
  `TickPassHookTests` pins the order; `SimBenchmark --tick-passes` prints the
  times.

Why: there is one rule set, so a rule change is made once and every digest,
replay and save checks it. Phases let a dense material pass use several cores
while staying reproducible for every worker count, measured by
`SimBenchmark --phased`.

## Rigid Body Commands

`SimulationCommand` is extended with a `kind` field to carry rigid-body lifecycle
commands without breaking existing enqueues. The single `TickCommandQueue`
(tick → [SimulationCommand]) keeps ordering simple: all commands for tick *t*
apply in enqueue order before the material pass.

```swift
public enum CommandKind: UInt8 {
    case material = 0
    case spawnRigidBody = 1
    case despawnRigidBody = 2
    case applyImpulseToRigidBody = 3
}
```

**Convenience constructors:**

- `SimulationCommand.spawnRigidBody(tick:, id:, aabb:, position:, velocity:, angle:, angularVelocity:, mass:, restitution:, lifetimeTicks:)`
- `SimulationCommand.despawnRigidBody(tick:, id:)`
- `SimulationCommand.applyImpulseToRigidBody(tick:, id:, impulse:, at:)`

Rigid-body commands are applied in the command phase (step 2 of `advance`),
after material commands and before the material pass. They do not count against
`maxSpellCommandsPerTick` (they are not spells). The simulation caps active
bodies at `maxRigidBodiesPerTick = 256` (lowest IDs kept for determinism).

---

After commands, the material pass visits the acting cells in the order of the
[material pass](#material-pass-schedule): phase by phase, tile by tile, and in
increasing world y then x within a tile. A cell displaced into a position is
marked so it cannot be processed again that tick. Updates are immediate: the
first actor to claim an empty cell wins, and later actors see prior movement and
reactions.
Empty and solid do not act. Sand attempts down, then the two down-diagonals;
water and oil do the same and then attempt the two horizontal neighbors. In
this discrete density approximation sand may displace water or oil, and water
may displace oil only when moving down or diagonally down. Oil displaces neither
water nor sand; no liquid displaces its own kind. The ordered movement candidates
are tried as usual, so an earlier empty candidate beats a later displacement.
Diagonal movement requires the adjacent horizontal cell to be empty and active for liquids;
powders require only the diagonal target cell to be empty.
Only a target that has not already moved can be displaced. The displaced liquid
is relocated to the first empty side of the destination in a randomly ordered
side scan (left then right, or right then left), then to the cell found
searching upward in the destination column. The actor's vacated cell is
available. The upward search does not pass occupied cells: it stops at the first
occupied cell above the destination other than the actor's, so only the cell
directly above the destination can take the liquid. It is capped at four rows
above the actor and stops at the world or active-region boundary; if no slot
exists that candidate is rejected and later candidates are tried. Both relocated liquid and actor are marked moved. Their
thermal states are captured before any writes, including when the displaced
cell takes the actor's vacated position; no aliasing or duplication is
intended.
Otherwise the first empty in-bounds destination wins. The left/right preference
for diagonal and horizontal choices comes from the keyed draws of each
processed cell that `usesDirection`; a cell's draws are numbered in call order,
starting with the direction bit:
- One draw for the per-cell `direction` bit (shared by all `usesDirection`
  materials: sand, water, oil, fire, etc.).
- For liquids (water, oil, blood, lava, acid, slime, magic liquid):
  one draw for diagonal order (down-left vs down-right), one draw for horizontal
  order (left vs right), per cell per tick.
- One draw for displacement side scan (left vs right) per displacement event.
- Steam, fire, acid, and other `usesDirection` materials consume draws per
  their specific behaviors.
Materials that do not use direction draw nothing.
Seed initializes the random state; all arithmetic wraps modulo 2^64.

Immutable shared per-material behavior classes calculate movement and thermal
actions; cell state is never stored in them. Pitch remains ID 5 and blocking,
even while orange/burning. Oil is nonblocking and uses the same liquid movement
and shared flammable reaction rules through immutable composition.
Heat is energy, stored as temperature and latent heat (see
[Heat](materials-reactions.md#heat)). A heat transfer adds 1,600 energy units,
100 °C for a flammable cell; at 270 °C pitch ignites, with burn age zero. An unburning,
heated pitch cell cools by 40 units on each of its processed turns, down to
the ambient temperature. Oil ignites at 220 °C, also cools by 40 units when unburning, and burns away after
48 processed burning turns. Fire and burning flammable cells increment their
respective UInt16 ages saturating at 65535. Starting with age zero, they can
transfer heat starting at age 2.
Fire expires to empty after its 32nd processed turn; burning pitch burns away
to empty after its 64th processed turn. Their last turns can still transfer heat.
Ignition does not advance burn age that tick. Fire is thus able to
ignite pitch from a single paint, and burning cells can independently spread.

Each source checks down, left, right, up for water first. Fire consumes the
first water and pays for the steam from its own heat until it is used up, after
about four cells; burning pitch or oil boils the first water, goes out and keeps
what heat is left, retaining its material. Unlit flammable material boils water
only when its heat above the ambient temperature covers the price.
Oil resolves its quench, burning/cooling and heat callbacks before its own
movement. If hot oil acts while cardinal water is present, quenching consumes
that water and the oil does not move that turn. A water or sand actor that
displaces oil first carries its current state without invoking an oil callback;
the moved oil cannot act again that tick. It may quench on a later tick.
Water can have moved earlier in the tick. Without quenching, a source transfers
to at most one eligible nonburning flammable cell among all eight neighbors per tick. Eligible
targets are ordered down, left, right, up, down-left, down-right, up-left,
up-right, then rotated by source age modulo
eligible count; the warmest target in whole units of 40 is selected, using the first rotated target
for equal warmth. Completing warmer targets avoids endlessly diluting heat, while
excluding burning targets permits branches to be served. This is bounded
fairness for stable neighborhoods with sufficient source lifetime, not a
promise under moving water, competing sources, deferral, or changing terrain.
Before applying heat to the selected flammable cell, that cell checks its own currently
edge-adjacent accessible water in down/left/right/up order. If present, it consumes
the first water and keeps its own heat instead of receiving any, even if it was
cold before this attempt. This still spends the source's one target for the
tick; the source does not try another target and does not extinguish. That
water may already have moved. A source's own adjacent water still takes
priority and extinguishes or quenches the source before it selects a target.
The target-side check observes only the active region;
water in a frozen chunk cannot be consumed.
The first source in pass order claims a target per global tick.
A heated or quenched target cannot subsequently act or be heated that tick;
a target that already had its own turn may be heated after cooling on that
turn, but cannot act again. A quenched target cannot reignite that tick.
Oil resolves its thermal action at its starting position before attempting its
liquid move; quenching consumes the turn, and burnout removes the cell without
moving. Otherwise its updated thermal state follows it to its destination.
Heating or quenching an oil target claims it for the tick and prevents its
movement or own reaction in that tick; if it already moved it cannot be heated.
Newly ignited cells never spread on their ignition tick. Diagonal heat passes
between solid corners; diagonal water never quenches either source or target.
Thermal choices are not random. This expanded neighborhood intentionally changes
old seeded replays when diagonal candidates are present. Beacon Run separately samples the completed
material state for character damage as described in [Beacon Run](beacon-run.md). Frozen chunks neither
cool nor age, and exchange no heat across the active boundary.

## Velocity-driven material travel

`Simulation` stores signed Int32 Q8 `velocityYQ8` and
`travelRemainderQ8` per cell (8 bytes per cell); positive Y is upward. Sand
accelerates by -128 per processed tick to -512, water by -128 to -768, and
Steam by +128 to +1024. The signed remainder is divided by 256 using truncation
toward zero and retained in [-255, 255]. Sweeps check every intermediate cell,
and are limited to 2 sand, 3 water, or 4 Steam cells per turn. A first-cell
blockage uses the existing material-specific candidates and displacement rules;
a later blockage stops at the last clear cell. Landing or fallback clears the
actor's motion. Clear vertical travel retains its fractional remainder.

Motion follows a moving cell and any liquid displaced by it. Explicit
replacement, clearing, transformation, and newly created cells reset motion.
A command that repaints a cell with the material it already holds (a held brush or
pour) keeps its motion. Motion-only changes touch and dirty their chunk. Active-region restrictions
apply to every intermediate cell, so a sweep cannot enter a frozen chunk.
Steam cools and condenses in the heat exchange pass, after all movement; Steam movement does not wait
on `steamDragPhase`, which it leaves unchanged.
