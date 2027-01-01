# Snapshots and digest

## Snapshots and digest

`snapshot` is a complete immutable Swift value for the last completed tick,
including seed, RNG state, and all nonempty chunks in increasing chunk y then
x order. Arrays use Swift value semantics: retaining a snapshot preserves its
contents as the simulation advances. A renderer may do a full resync from any
snapshot; absence of a previously seen chunk means removal, even when revisions
were skipped. The renderer must retain or copy any storage used by asynchronous
GPU work until completion; concrete GPU upload buffering and synchronization are
not implemented.

**Ambient temperature.** A snapshot also carries the world's ambient field, which
empty cells are at (`temperatureCelsius(at:)`). It follows from the level or the
world seed, so the digest leaves it out while equality compares it: two
snapshots with equal digests can still differ in it.

**Buffer ownership.** A snapshot shares a chunk's array buffers with the live
world until the simulation writes them. The write then goes to another buffer,
and the live array keeps the replaced one as a spare: at most two spares per
array of a written chunk. The simulation writes into a spare again only once
nothing else references it, neither a snapshot nor an array read from one;
otherwise it allocates. Snapshots carry no spares, so holding one keeps none of
them alive.

- Buffers are reused without allocation while readers hold no older publishes
  than the app does. A reader that holds older ones makes the simulation
  allocate again: its snapshots stay correct, but the write is not free.
- A snapshot's chunk entries sit in a table shared with the snapshot cache.
  The cache holds up to three tables and never writes one that a snapshot
  references; free tables are emptied at the start of `advance`, before any
  cell write, so they never keep a chunk's buffers from being reused.
- A chunk releases its spares when it sleeps. A sleeping chunk that the phased
  pass still holds writable, because a neighbour is awake, keeps them and
  releases them at the end of the first tick it is no longer writable. A chunk
  that alternates between sleep and wake allocates on each wake.
- Recycling changes no snapshot contents, digest or save format.

## Incremental snapshots

On steady-state ticks the simulation publishes an `IncrementalSnapshot`
alongside the full `SimulationSnapshot`. It contains three fields:

- `dirty: [ChunkSnapshot]` — chunks that changed this tick, each a fresh copy
  of the live chunk's cells, thermal states, and motion arrays. The array is
  sorted by (chunkY, chunkX) for deterministic replay order.
- `removed: Set<ChunkPosition>` — chunk positions deallocated this tick
  (occupied count reached zero). Chunks deallocated and re-created in the same
  tick are excluded from `removed` and appear only in `dirty`.
- `allKeys: Set<ChunkPosition>` — the full validity set of all active chunk
  positions after this tick (in-rect allocated slots plus overflow chunks).

**Call order (single simulation worker thread, per tick):**

1. `snapshot` — the full snapshot, assembled from a cache of chunk entries kept
   on the simulation (shared with a copy until either is first advanced or
   written; used only on the thread that owns the value). Every build checks
   the cached position set against the live chunks (in-rect allocated slots
   plus overflow) and re-sorts the positions only when the set changed. It
   then rebuilds each entry from the live chunk
   storage and writes it into the cache only when its buffers differ from the
   stored entry, so a build that changes no entry never copies the chunk
   table or its key set (it can still allocate the dirty array and the entity
   arrays). The entries live in a `SnapshotChunkTable`, a class box that
   `IncrementalChunks.all` shares with the cache; the cache keeps a ring of up
   to three tables (the current one and two spares). A table that a snapshot
   references is never written, so a published snapshot never changes. The
   build updates the current table in place when nothing else references it,
   republishes a clean held table with no write, and otherwise writes a free
   spare. Free tables are emptied at the start of `advance`, before any cell
   write, so their entries do not pin chunk buffers. When every table is held,
   the build makes one new table holding one copy of the entries. While a table
   is in the ring, its old entries are released on the simulation thread. When
   every table is held, the build also drops the older spare from the ring while
   a reader still holds it, so that table and its entries are freed on whichever
   thread lets go of it last.
   The cache stores no tick or stamp, so a skipped build, a second build in
   one tick or a build on another copy leaves it correct.
2. `incrementalSnapshot` — builds the incremental payload from the current
   `dirtyChunks` and `removedChunksThisTick` sets **without draining them**.
   It reads the live chunk data (sharing buffers with the full snapshot via
   Swift COW) and the validity set, which is the cached key set when it
   matches the live chunks. It never changes the cache, so it may run before
   or after `snapshot`, or alone.
3. `takeDirtyChunks()` / `takeRemovedChunks()` — drain the internal dirty and
   removed sets, bumping `dirtyGeneration`. Draining is optional: `advance`
   clears both sets itself, and the app host never drains. A caller that drains
   does so after both snapshots are captured.

**Copies.** A copy shares chunk storage and the snapshot cache until its first
advance or cell write, when it takes its own chunk storage and an empty
snapshot cache. Draining dirty or removed chunks changes only the value's own
sets. Reading `snapshot` on an unmutated copy may refresh the shared cache;
every build checks it against the live chunks, so this never changes what
another copy publishes. A value and its unmutated copies must stay on one
thread or isolation domain (`Simulation` is not `Sendable`).
`storageCopyCount` counts the replacements; a value that is never copied keeps
it at zero.

The `SimulationSnapshot.digest` (FNV-1a v24) is computed from the full snapshot
only. The incremental path does not affect the digest; equal full snapshots
always produce equal digests regardless of whether an incremental snapshot was
also published.

**Renderer consumption:** The renderer receives a `SnapshotBundle` containing
both snapshots. It feeds `IncrementalSnapshot.removed`, `.dirty`, `.allKeys`,
the current atlas keys, the visible chunk region, and an optional residency
mask (`residentChunks` from `StreamedWorld`, `nil` for Cave Run) into
`ChunkAtlasPlanner.plan(...)`. The planner returns `evict` (positions to remove
from the atlas), `upload` (dirty chunks to re-upload, filtered by the residency
mask when present), `retain` (positions to keep), and `unloaded` (visible
chunks outside the residency mask, drawn with an unloaded fill). This
incremental atlas update replaces the former full-viewport-texture rebuild.

**Verification:** `IncrementalSnapshotTests` covers deterministic ordering,
digest invariance, dirty/removed/allKeys precision, and reconstruction
correctness. `SimBenchmark --incremental` measures publish proxy time (snapshot
+ incrementalSnapshot + drain), dirty-chunk ratios, and digest match across
seeds.

Each `ChunkSnapshot.thermalStates` array uses the same indices and length as
`cells`. `SimulationSnapshot.thermalState(at:)` provides a checked lookup,
returning `.zero` for an empty position; snapshot equality includes thermal data. Arrays
have value semantics and do not share mutable per-cell objects with the world.

The `digest` is FNV-1a 64-bit, wrapping modulo 2^64. It hashes little-endian
64-bit words: digest version 24, seed, completed tick, RNG state, chunk count,
then for each sorted chunk signed two's-complement x and y as 64-bit words,
followed by 4,096 material identifier bytes in row-major order, then 4,096
thermal records in the same order. Each record is ten bytes, every
two-byte field little-endian: burning as one byte 0 or 1, burn elapsed,
fire elapsed, temperature and latent heat (two's complement), and turn count as
one byte. `steamDragPhase` is left out. Then the two Int32 motion arrays,
the rigid bodies and the liquid flow block (see Digest Version 21, 23 and
24 below). Live debris is published but not hashed here; the run digests
fold it (see [Debris words](#debris-words)).
A change of simulation rules changes replay outcomes without changing the byte
layout, so digests of different rule sets are not comparable as evidence of
equal future behavior.
Prior digest versions are not compatible. It includes the
completed world and RNG state, **not queued future commands**; equal digests
alone do not establish equal future inputs. It is not a cryptographic hash,
save format, or cross-device determinism certification.
There is no save migration.

## Cave Run session digest (creatures and debris)

`SimulationSnapshot.digest` covers material/thermal/motion state, rigid bodies and
the liquid flow field only (digestVersion 24); creatures are session state owned by `CaveRun`, and
debris is simulation state outside the snapshot digest. A
separately computed `CaveRun.sessionDigest` folds both so golden
replay runs can verify identical health, armor, statuses and matter in flight at
every tick without touching the snapshot contract.

**Layout** (FNV-1a 64-bit, little-endian 64-bit words, same `fnv1aAppendWord` as
`SimulationSnapshot.digest`):

```
simulation.snapshot.digest (word)
player health in thousandths (word)
creature count (word)
for each creature, ascending id:
    id (word)
    kind index (word)            // Creature.Kind.allCases.firstIndex
    state index (word)           // Creature.State.allCases.firstIndex
    position.x (word, two's-complement Int64 bit pattern)
    position.y (word, two's-complement Int64 bit pattern)
    direction (word, two's-complement Int64 bit pattern)
    health (word, two's-complement Int64 bit pattern)
    armor (word, two's-complement Int64 bit pattern)
    damageCooldown (word, two's-complement Int64 bit pattern)
    stateTicks (word, two's-complement Int64 bit pattern)
    phase (word, two's-complement Int64 bit pattern)
    movementPhase (word, two's-complement Int64 bit pattern)
    bitePauseRemaining (word, two's-complement Int64 bit pattern)
    statuses count (word)
for each active status, rawValue order:
    status rawValue (word)
    remainingTicks (word, two's-complement Int64 bit pattern)
    source rawValue (word)
    potency (word, two's-complement Int64 bit pattern)
only while the player has a status: the player's statuses
the debris words (below), also when there is no debris
only on a level with a boss: the encounter block, tagged 0x424F_5353
    (cave-world-and-cave-run.md, "Determinism and replay")
```

### Debris words

`DebrisState.appendDigest` folds the live debris into `CaveRun.sessionDigest`
(before the boss encounter, when the level has one) and, as its last item, into
`StreamedRun.stateDigest` ([world streaming](world-streaming.md)), one
`fnv1aAppendWord` word per value:

```
particle count
next debris id
for each particle, ascending id:
    id
    material rawValue
    position x, position y (Q8, Int32 bit patterns, zero-extended)
    velocity x, velocity y (Q8, Int32 bit patterns, zero-extended)
    gravityFactor
    lifetimeTicks
    age
    origin rawValue (0 explosion, 1 thrown)
only while material throws are queued:
    throw count
    for each throw, in queue order:
        least x, least y, greatest x, greatest y (Int64 bit patterns)
        impulse x, impulse y (Q8, Int32 bit patterns, zero-extended)
        cell limit
        matter rawValue (0 liquid, 1 sand)
```

The two header words are folded without any debris too, so the next id a blast
or a throw would hand out is part of what a replay pins. These words belong to
the run digests only: `SimulationSnapshot.digest` covers neither debris nor the
[queued throws](debris-particles.md#material-throws), so they do not count toward
`digestVersion`.

**Creature wand tail.** A living creature that holds a `wandController` (the
`hexmage`) appends, after its statuses and any relation words, these words from
`WandController.saveRuntimeState()`: the tag `0x5741_4E44` ("WAND"), mana, cast
state tag (idle 0, casting 1, recharging 2), spell index (0 unless casting),
ticks left in that state (0 when idle), next slot index, cooldown count, each
cooldown, RNG state, then `windUpRemaining`. Other creatures, dead casters
included, append nothing, so populations without a living caster digest as
they do without the tail. The modifier queue and pending aim offsets are not
hashed: creature loadouts hold no modifiers, and a loadout that does must add
them.

**Installed wand parts.** Only while a wand holds an installed-part record
(`Wand.installedParts`), after the player statuses and the debris and boss
words: the word `0xFF`, then for
each such wand in index order its index and its core, grip and emitter, each as
words for part type, tier, the `WandStatDeltas` fields in declaration order
(two's-complement), flags, the `partId` UTF-8 byte count and then one word per
byte. Runs without a record digest as they do without this tail, and
`CaveRun.carriedParts` is not folded. `SimulationSnapshot.digest` does not hold
the record, so `digestVersion` is unaffected.

**Version note:** `sessionDigest` has no version of its own and does not modify
`digestVersion` (in code `24`, see Digest Version 24 below). Runs containing
splitter species diverge from pre-split golden sessionDigests (expected rule
change); non-splitter replays are unaffected because appended catalog entries
keep `species(for:)` indices 0-16 stable.

**Creature death outputs:** remains (`corpse`, `bone`, `ash` and the species'
death fluid) are material cells, so they reach both digests through the
snapshot. Loot pickups (`CaveRun.pickups`) and a creature's `carriedFlask` are
in neither the snapshot, `SimulationSnapshot.digest` nor `sessionDigest`;
the digest version does not depend on them. Pickup replay equality is checked by
comparing `pickups` directly (`CreatureCorpseReplayTests`).

Presentation-only rasterization (`FixturePixels.rasterize` / `rgba`) accepts an
optional `frame:` counter for shimmer. The host passes `snapshot.tick`, not a
display frame count, so the same snapshot and viewport always produce identical
pixels and shimmer advances only when the simulation advances. This does not
affect the digest or snapshot equality.

---

## Digest Version 21 (liquid flow field)

**Digest version 21** hashes, after the chunk data, the rigid bodies and the
liquid flow field. Each chunk snapshot includes row-major `velocityYQ8` and
`travelRemainderQ8` Int32 arrays and a checked `SimulationSnapshot.motionState(at:)`
lookup; missing and empty cells read as zero. The arrays share copy-on-write
storage with deterministic chunk state; retaining an older snapshot isolates
both motion arrays from subsequent updates. Snapshot equality includes them.

**Layout** (after the header words and the sorted chunk records):

```
for each cell in row-major order within the chunk:
    velocityYQ8 (Int32, 4 little-endian bytes)
    travelRemainderQ8 (Int32, 4 little-endian bytes)
rigid body count (word)
for each rigid body, snapshot order:
    id, width, height, position x, position y, velocity x, velocity y,
    angle x, angular velocity x (words, two's-complement bit patterns)
flow count (word)
for each flow entry, ascending (chunkY, chunkX):
    chunk x (word, two's-complement Int64 bit pattern)
    chunk y (word, two's-complement Int64 bit pattern)
    dx (Int16, 2 little-endian bytes)
    dy (Int16, 2 little-endian bytes)
```

The flow block is the last thing hashed. Its entries are the published
`SimulationSnapshot.chunkFlows`, one per chunk with moved liquid; see
[liquid flow velocity](liquid-flow-velocity.md). Snapshot equality includes
`chunkFlows`.

**Snapshot fields:** `SimulationSnapshot.chunks` carries the motion arrays and
`SimulationSnapshot.chunkFlows` the flow field.

**Compatibility:** digests of different versions are not comparable. Equal
digests of a version that hashes this layout imply equal material, thermal and
motion state, rigid bodies and flow field.

**Save format impact:** every save format that restores a `Simulation` stores
the flow block, so the persisted digests hash the same bytes. The exact
digest-version check rejects every file of another version; the rules version
is unchanged by a digest-only change. See [save format](save-format.md).

## Digest Version 23 (debris lives until deposited)

**Digest version 23** hashes the words and layout of version 21. The version
word is the first word hashed. It marks two properties of the hashed worlds
that the layout does not show:

- Matter thrown by a blast is never dropped and comes to rest once it can reach
  an empty cell ([debris particles](debris-particles.md)), so a world after a
  blast holds different cells than under rules that drop debris.
- Worlds that `CaveWorldGenerator` builds from the biome roster hold the sealed
  structure rooms of its late stamping pass
  ([cave world and cave run](cave-world-and-cave-run.md#biome-structures)).

Every digest carries the version word, so a digest of a world without debris or
structure rooms differs between versions too.

## Digest Version 24 (temperature, latent heat and turn count)

**Digest version 24** is the current version: the layout of version 21 with
the two heat bytes removed from each cell's thermal record and its temperature,
latent heat and turn count appended, ten bytes in all
(`ThermalCellState.forEachDigestedByte`, the one definition that the snapshot
and the save codec share). Two worlds that differ in one of these fields evolve
differently, so the digest tells them apart.

**Snapshot fields:** `SimulationSnapshot.digestVersion = 24` and
`SaveCodec.digestVersion = 24`.

**Compatibility:** digests of different versions are not comparable. A save
whose header carries another digest version is rejected with
`unsupportedDigestVersion`; there is no migration.

**Rules version:** `SaveCodec.rulesVersion` is 41. Debris and the body splash are
simulation rules, so the rules version marks them. The body splash changes no
word of the snapshot digest and no word's meaning, so the digest version does not
mark it. Version 35 marks the run save's wand parts block, version 36 the terrain tier
materials and version 38 the caves with room for a 7 x 16 body; none changes a
word of the snapshot digest. Version 39 marks heat as energy and the turn count of
slime and magic liquid, which the snapshot digest hashes. Version 40 marks the
7 x 16 body itself and version 41 the turns of magic liquid that count; neither
changes a word of the snapshot digest.

## Streamed-world snapshots

A `StreamedWorld` publishes its simulation's ordinary `SimulationSnapshot`
with the same digest (v24): it holds the resident allocated chunks only. An
eviction is a removed chunk of the step's tick and an install is a dirty chunk
of the same tick, so both reach a publish taken after the step; the following
tick clears them. A resident chunk without cells is absent from the snapshot like
any empty chunk; renderers that must tell "not loaded" from "empty" need the
residency set (`StreamedWorld.residentChunks`). Because the residency schedule
decides what is simulated, a streamed digest is comparable only between runs
with the same seed, install budget and call sequence
([world streaming](world-streaming.md)).
