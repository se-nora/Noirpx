# Snapshots and digest

## Snapshots and digest

`snapshot` is a complete immutable Swift value for the last completed tick,
including seed, RNG state, and all nonempty chunks in increasing chunk y then
x order. Arrays use Swift value semantics: retaining a snapshot preserves its
contents as the simulation advances. A renderer may do a full resync from any
snapshot; absence of a previously seen chunk means removal, even when revisions
were skipped.

Each snapshot carries an `IncrementalChunks` struct with:
- `dirty: [ChunkSnapshot]` — chunks that changed this tick (fresh COW buffers)
- `fullKeys: Set<ChunkPosition>` — validity set of all live chunk positions
- `allCount: Int` — total live chunk count (= `fullKeys.count`)
- Internal `all: [ChunkSnapshot]` — full canonical array (dirty = fresh, clean = COW-shared)
- Internal `byPosition: [ChunkPosition: ChunkSnapshot]` — O(1) lookup
- Public `fullChunks` computed property — materializes all chunks in canonical order
- Public `chunk(at:)` method — O(1) chunk lookup by position

The simulation worker publishes an `IncrementalSnapshot` alongside each
`SimulationSnapshot` for consumers that need delta information:
- `dirty: [ChunkSnapshot]` — same as `IncrementalChunks.dirty`
- `removed: Set<ChunkPosition>` — chunk positions deallocated this tick
- `allKeys: Set<ChunkPosition>` — same as `IncrementalChunks.fullKeys`

Renderers and other consumers use `snapshot.chunks.fullChunks` for full resync
or `snapshot.chunk(at:)` for targeted lookup. There are no dirty notifications
outside of the published `IncrementalSnapshot`; the renderer must retain or
copy any storage used by asynchronous GPU work until completion; concrete GPU
upload buffering and synchronization are not implemented.
Each `ChunkSnapshot.thermalStates` array uses the same indices and length as
`cells`. `SimulationSnapshot.thermalState(at:)` and
`ResidentSnapshot.thermalState(at:)` provide checked lookups, returning
`.zero` for an empty position; snapshot equality includes thermal data. Arrays
have value semantics and do not share mutable per-cell objects with the world.

The `digest` is FNV-1a 64-bit, wrapping modulo 2^64. It hashes little-endian
64-bit words: digest version 3, seed, completed tick, RNG state, chunk count,
then for each sorted chunk signed two's-complement x and y as 64-bit words,
followed by 4,096 material identifier bytes in row-major order, then 4,096
thermal records in the same order. Each record is seven bytes: heat as a
little-endian UInt16, burning as 0 or 1, burn elapsed as a little-endian UInt16,
and fire elapsed as a little-endian UInt16. Version 3 differs from version 2
even for zero-thermal worlds; version 2 distinguished the 64-wide layout from
version 1's 16-wide layout. The stage-3 physics change keeps the stage-2 v3
byte layout but changes the simulation rules and therefore is not replay
compatible; old digests are not comparable as evidence of equal future behavior.
The later target-side water-priority correction, oil addition and liquid-density
rules also change replay outcomes
without changing the v3 byte layout.
Prior digest versions are not compatible. It includes the
completed world and RNG state, **not queued future commands**; equal digests
alone do not establish equal future inputs. It is not a cryptographic hash,
save format, or cross-device determinism certification.
Resident snapshots have no digest; their equality includes thermal data but
their deadline-dependent scheduling still precludes a replay guarantee.
There is no save migration.

## Cave Run session digest (creatures)

`SimulationSnapshot.digest` covers material/thermal state only (`digestVersion`
16 — see note below); creatures are session state owned by `CaveRun`. A
separately computed `CaveRun.sessionDigest` folds creature state so golden
replay runs can verify identical health, armor, and statuses at every tick
without touching the snapshot contract or forcing a `digestVersion` bump.

**Layout** (FNV-1a 64-bit, little-endian 64-bit words, same `fnv1aAppendWord` as
`SimulationSnapshot.digest`):

```
simulation.snapshot.digest (word)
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
    statuses count (word)
for each active status, rawValue order:
    status rawValue (word)
    remainingTicks (word, two's-complement Int64 bit pattern)
    source rawValue (word)
    potency (word, two's-complement Int64 bit pattern)
```

**Important version note:** The in-code `digestVersion` is `16` (see Digest Version 16
below). `sessionDigest` does not modify `digestVersion` — creatures remain transient
session state and are never persisted. Runs containing splitter species diverge from
pre-split golden sessionDigests (expected rule change); non-splitter replays are
unaffected because appended catalog entries keep `species(for:)` indices 0-16 stable.

Presentation-only rasterization (`FixturePixels.rasterize` / `rgba`) accepts an
optional `frame:` counter for shimmer. The host passes `snapshot.tick`, not a
display frame count, so the same snapshot and viewport always produce identical
pixels and shimmer advances only when the simulation advances. This does not
affect the digest or snapshot equality.

---

## Digest Version 16 (Rigid Bodies)

**Digest version 16** extends v15 by appending rigid body state after chunk data.
Rigid bodies are authoritative simulation state (not presentation-only like
projectiles/debris/blastFlash), so their state is included in the digest.

**v16 layout (additional words after v15 chunk data):**

```
bodyCount (UInt64)
for each body in id order:
    id (UInt64)
    width (UInt64)
    height (UInt64)
    position.x (Int64 sign-extended from Int32)
    position.y (Int64 sign-extended from Int32)
    velocity.x (Int64 sign-extended from Int32)
    velocity.y (Int64 sign-extended from Int32)
    angle (Int64 sign-extended from Int32)
    angularVelocity (Int64 sign-extended from Int32)
```

All words FNV-1a hashed in little-endian byte order using the same `appendWord`
function as v15.

**Snapshot fields:** `SimulationSnapshot.rigidBodies: [RigidBodySnapshot]` added
(sorted by id). The snapshot also includes `SimulationSnapshot.digestVersion = 16`.

**Compatibility:** v16 digests are not comparable with v15 digests. Equal v16
digests imply equal rigid body state (positions, velocities, angles) in addition
to equal material/thermal state.

**Save format impact:** `SaveCodec.rulesVersion = 10`, `SaveCodec.digestVersion = 16`.
Rigid bodies are **not saved** (transient session state, like debris). Old saves
(rulesVersion 9) are rejected with `SaveError.unsupportedRulesVersion(9)`.
