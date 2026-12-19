# Liquid Flow Velocity — Interface Contract

*Design note for the `liquid-flow-velocity-exploration` spike. Present-tense blueprint per AGENTS.md §6.*

---

## 1. Current Liquid Movement in SimulationCore

### 1.1 Core Movement Logic

| Aspect | File | Lines | Notes |
|--------|------|-------|-------|
| Liquid destination ordering (down → diagonals → horizontals) | `Sources/SimulationCore/Materials/LiquidMovementBehavior.swift` | 6–39 | Randomizes diagonal/horizontal order each attempt via `rng()` |
| Velocity resolution for water/steam/sand | `Sources/SimulationCore/Materials/MaterialVelocityResolver.swift` | 4–157 | Q8 vertical velocity (`velocityYQ8`), gravity/terminal, `travelRemainderQ8` sub-cell carry |
| Displaced liquid side/upward scan | `Sources/SimulationCore/Materials/MaterialMovement.swift` | 7–32 | Side first, then upward up to 256 cells; hard cap |
| Per-cell motion state | `Sources/SimulationCore/World/MaterialMotionState.swift` | 1–12 | `velocityYQ8: Int32`, `travelRemainderQ8: Int32` |
| Chunk storage of motion arrays | `Sources/SimulationCore/Session/Simulation.swift` | 13–18, 45–46 | `velocityYQ8: COWArray<Int32>`, `travelRemainderQ8: COWArray<Int32>` per `SimulationChunk` |
| Scan pass cell processing order | `Sources/SimulationCore/Session/Simulation.swift` | 806–910 | Chunk-row-band-major: chunkY → localY → chunkX → localX (global y-then-x) |
| Phased pass cell processing | `Sources/SimulationCore/Session/PhasedWorker.swift` | 203–341 | Same logic, checkerboard phases, worker-local RNG keyed by (tick, x, y, drawIndex) |
| Snapshot publication (includes motion) | `Sources/SimulationCore/Session/SimulationSnapshot.swift` | 112–121, 169–172 | `motionState(at:)` lookup; the digest hashes both arrays per cell |
| ChunkSnapshot storage | `Sources/SimulationCore/World/ChunkSnapshot.swift` | 6–17, 39–47 | COW arrays for `velocityYQ8`, `travelRemainderQ8` |

### 1.2 What Exists Today

- **Vertical motion only**: `velocityYQ8` (signed Q8 cells/tick) and `travelRemainderQ8` carry sub-cell travel between ticks.
- **No horizontal velocity**: `material-horizontal-velocity` (Goals/Todo/material-horizontal-velocity.md) plans to add `velocityXQ8` and `travelRemainderXQ8` for sand/water, with air drag and hard cap 2048 Q8.
- **Liquid movement is discrete per tick**: water chooses from destinations (down, diag, horizontal) via `LiquidMovementBehavior.destinations()`. The *actual* move is a cell swap or vertical move of N steps (from `MaterialVelocityResolver`). No per-cell flow vector is stored; the per-chunk field of section 4 records the displacements.
- **Per-tick displacement is known during the pass**: in `applyVerticalMove` and `set()` the source→destination is explicit. In phased pass, `applyVerticalMove` (PhasedWorker.swift:524–552) does the same.
- **Snapshot already publishes `velocityYQ8`/`travelRemainderQ8`** — but these are *per-cell persistent vertical motion state*, not the per-tick flow velocity a consumer would use to push a character.

### 1.3 Where Flow Velocity Could Be Derived

1. **During the material pass** (scan or phased): when a liquid cell moves, its displacement (Δx, Δy) in cells is known. Could accumulate into a per-cell or per-chunk field.
2. **From persistent vertical motion state**: `velocityYQ8` approximates downward speed; but horizontal component is missing until `material-horizontal-velocity` lands.
3. **From snapshot delta**: compare two consecutive snapshots' liquid positions → per-cell displacement. Stale for mid-tick consumers; needs full snapshot retain.
4. **Coarse chunk flow**: aggregate all liquid displacements in a chunk per tick → one vector per chunk. Cheaper, lower resolution.

---

## 2. Candidate Designs Comparison

All designs assume the query is **read-only** and **deterministic**. Consumers: character, rigid bodies, creatures, audio. The owning layer is `SimulationCore` (the single simulation owner).

### Design A — Per-Cell Flow Velocity Accumulated During Material Pass

**Mechanism:** During `advance()` (both scan and phased), when a liquid cell moves, compute its displacement `(dx, dy)` in Q8 cells/tick and write into two new per-cell arrays `flowVXQ8`, `flowVYQ8` in `SimulationChunk`. Reset to 0 at tick start for cells that move; cells that don't move retain 0. Publish via `ChunkSnapshot` and `SimulationSnapshot.liquidVelocity(at:)`.

| Criterion | Assessment |
|-----------|------------|
| **Determinism** | ✅ Same displacement logic in scan and phased; phased workers write disjoint cells (tile separation ≥32, reach ≤4). RNG draws identical (keyed by tick, cell, drawIndex). Digest identical per worker count. |
| **Per-tick cost** | ⚠️ Extra 2 × 4096 `Int32` writes per active chunk with moving liquid. Write bandwidth: ~32 KB/chunk. For 250 active chunks (sand_avalanche P95) = 8 MB writes/tick. Within 8 ms budget on M3 (~28 µs base), but adds allocation pressure if not COW-friendly. Must reuse arrays like `velocityYQ8`. |
| **Memory** | +2 × 4096 × 4 B = 32 KB/chunk. 256 chunks = 8 MB. Acceptable for resident; streamed world caps at ~1,024 simulated chunks = 32 MB. |
| **Snapshot/save/digest** | New arrays in `ChunkSnapshot` → `SimulationSnapshot` → digest. Requires a `digestVersion` bump. Save format: `SaveCodec.isValidMotion` must allow liquids to carry flow velocity (currently rejects non-zero on water). `rulesVersion` bump. Migration: reject old saves (per policy). |
| **Chunk dirty tracking** | Writing `flowVXQ8`/`flowVYQ8` publishes the chunk (via `publishIfChanged` in a `setMotionState`-like path, with both fields added to `StoredCell`). Clean chunks share COW buffers. No extra dirty churn if written same tick as material move. |
| **Parallel chunk stepping** | Phased workers write disjoint cells → no conflicts. Merge phase (serial) just commits arrays already unique. |

---

### Design B — Explicit Per-Cell Liquid Velocity State (Persisted)

**Mechanism:** Extend `MaterialMotionState` with `flowVXQ8`, `flowVYQ8`. Liquid behaviors (`WaterBehavior`, `LavaBehavior`, etc.) *set* this state during resolution based on chosen destination and pressure/neighbors. The velocity persists across ticks like `velocityYQ8`. Consumers read the authoritative per-cell flow vector.

| Criterion | Assessment |
|-----------|------------|
| **Determinism** | ✅ State updated in same deterministic resolution. Phased workers write disjoint cells. |
| **Per-tick cost** | ✅ No extra writes beyond what behavior already does (one `setMotionState`-like call). But behavior logic must *compute* flow from pressure/density — adds CPU in `MaterialVelocityResolver` or behavior `resolve()`. |
| **Memory** | Same as Design A (+32 KB/chunk). |
| **Snapshot/save/digest** | Same impact as Design A (new fields in `MaterialMotionState`, `ChunkSnapshot`, a digest bump, save `rulesVersion` bump). |
| **Chunk dirty tracking** | Same — writing motion state marks dirty. |
| **Parallel chunk stepping** | Same — workers write disjoint cells. |
| **Semantic difference** | This is *persistent flow state* (like vertical velocity), not per-tick displacement. Better for "flowing river" feel; worse for "splash pushed me once". |

---

### Design C — Coarse Per-Chunk Flow Field (Snapshot-Derived) ✅ **CHOSEN**

**Mechanism:** No per-cell storage. While `advance()` runs, liquid displacements are recorded at each move-application site and summed per destination chunk; when the pass completes the sums become one `FlowVelocity { dx: Int16, dy: Int16 }` per chunk with moved liquid. `Simulation.chunkFlows: [ChunkPosition: FlowVelocity]` holds the map and `SimulationSnapshot` publishes it as a sorted array. `liquidVelocity(at:)` returns the chunk's flow for a liquid cell, zero otherwise. Consumers see a piecewise-constant field.

| Criterion | Assessment |
|-----------|------------|
| **Determinism** | ✅ Computed from deterministic displacements recorded at move sites. Must be computed *after* material pass, before snapshot. Phased merge is serial → single thread computes. Worker-count independent (disjoint tiles, order-independent sums). |
| **Per-tick cost** | ✅ Minimal: iterate dirty chunks (≤ active chunks), sum recorded displacements. ~250 iterations/tick. Negligible CPU. Recording adds O(moving cells) integer adds at move sites (already visited). |
| **Memory** | ✅ Tiny: 1 × 4 B × active chunks. ~1 KB for 250 chunks. |
| **Snapshot/save/digest** | ⚠️ New field in `SimulationSnapshot` (not `ChunkSnapshot`). The digest includes the chunk flows (digest v21) and every save format that restores a `Simulation` stores them, so a restored session reports the flows it was saved with. Older files are rejected by the exact digest-version check; `rulesVersion` is unchanged. |
| **Chunk dirty tracking** | No per-cell writes → no extra dirty marks. Only the map update (serial). |
| **Parallel chunk stepping** | ✅ Trivial — single-threaded after merge. |
| **Resolution** | ⚠️ 64×64 cells share one vector. Character (≈10 cells wide) sees same push across body. Acceptable for "current pushes you" feel? Noita uses per-cell but coarse is defensible. |
| **Staleness risk** | Snapshot published *after* tick. Consumers querying mid-tick (if any) see previous tick's flow. Current architecture: `CaveRun.advance` → snapshot → host reads snapshot → character advance. So query is always on completed tick's snapshot. Safe. |

---

### Design D — Hybrid: Per-Cell Vertical Flow from Existing State + Coarse Horizontal (Deferred)

**Mechanism:** Use existing `velocityYQ8` (scaled) as vertical flow component for liquids. Horizontal flow = 0 until `material-horizontal-velocity` lands, then use its `velocityXQ8`. `liquidVelocity(at:)` returns `(velocityXQ8, velocityYQ8)` for liquid cells, `(0,0)` otherwise. No new storage.

| Criterion | Assessment |
|-----------|------------|
| **Determinism** | ✅ Reuses existing deterministic state. |
| **Per-tick cost** | ✅ Zero extra. |
| **Memory** | ✅ Zero extra. |
| **Snapshot/save/digest** | ✅ Zero change — already in the snapshot and digest. |
| **Chunk dirty tracking** | ✅ None. |
| **Parallel chunk stepping** | ✅ None. |
| **Fidelity** | ⚠️ Vertical flow only until horizontal velocity lands. `velocityYQ8` is *persistent terminal-clamped* state, not per-tick displacement. A water cell at terminal (-768 Q8) pushes down constantly even if blocked sideways. Not "flow along a channel". |
| **Timing** | `material-horizontal-velocity` is priority 26 (this spike is 29). If we pick this, character coupling blocks on priority 26. |

---

## 3. Chosen Design: Design C — Coarse Per-Chunk Flow Field (Snapshot-Derived)

### Rationale against all criteria

| Criterion | Design C Wins Because |
|-----------|----------------------|
| **Determinism** | Computed once per tick after serial merge; identical for all worker counts; no per-cell RNG or write ordering issues. Recording at move sites (scan + phased) is order-independent (sums) → worker-count digest independence (PLAN.md §408–410). |
| **Per-tick cost (8 ms p95)** | Negligible: O(dirtyChunks) ≈ 200–250 iterations, integer adds. Recording at move sites adds O(moving cells) adds at sites already visited. PLAN.md §168 shows base tick 2–28 µs; this adds <1 µs. |
| **Memory** | ~1 KB vs 8–32 MB for per-cell. Critical for streamed world's acting-cell budget (PLAN.md §205–211) — per-cell arrays would increase resident memory and eviction cost. |
| **Snapshot/save/digest** | Saved and hashed field in `SimulationSnapshot` that feeds the character push ([4.8](#48-character-coupling)) and no material rule. Digest v21 includes chunk flows, and the saves store them, so load then advance reproduces the never-saved run's digests unless the character was saved mid-push (4.8). Recording changes no cell state and leaves `rulesVersion` alone. The push that reads it is rules version 29. |
| **Chunk dirty tracking** | Zero impact — no per-cell writes. |
| **Parallel chunk stepping** | Trivial: single-threaded after phased merge. |
| **Query resolution** | 64×64 chunk granularity. The character samples one chunk: the one holding its body-centre cell. Acceptable for "river pushes you" feel; Noita's feel comes from *any* push, not per-pixel precision. Can refine later if needed (Design A as follow-up). |
| **Mid-tick staleness** | Not an issue: consumers query `SimulationSnapshot` (published after tick). `CaveRun` flow: `advance()` → `snapshot` → `FixtureCharacter.advance(snapshot)`. |

### Risks accepted

- Coarse resolution may feel "blocky" in narrow channels. Mitigation: if playtest shows issue, Design A follow-up adds per-cell refinement.
- Per PLAN.md §414–415, cross-device determinism is unverified and not relied on for saves; session digests are for golden replays *within* a run.

---

## 4. Query Contract

### 4.1 Types and signature

```swift
// SimulationCore/Session/FlowVelocity.swift
// Distinct from the audio-side CellVelocity (whole cells per tick, Int8).
public struct FlowVelocity: Equatable, Hashable, Sendable {
    public var dx: Int16  // Q8 cells per tick (256 = 1 cell/tick), positive = right
    public var dy: Int16  // Q8 cells per tick, positive = up (CellPosition convention)
    public static let zero = FlowVelocity(dx: 0, dy: 0)
    public static let maximumMagnitudeQ8: Int16 = 2048  // 8 cells per tick
}

public struct ChunkFlowVelocity: Equatable, Hashable, Sendable {
    public var position: ChunkPosition
    public var velocity: FlowVelocity
}

// On SimulationSnapshot
public let chunkFlows: [ChunkFlowVelocity]  // sorted by (chunkY, chunkX)
public func liquidVelocity(at position: CellPosition) -> FlowVelocity

// On Simulation (read-only outside the type)
public private(set) var chunkFlows: [ChunkPosition: FlowVelocity]
```

Positive y is up, as in `CellPosition`. The audio-side `CellVelocity` uses
"positive = down"; it is a different type and is not converted.

### 4.2 Recording

- Only moves whose moved material is a liquid count (`Material.isLiquid`).
- A move is recorded where it is applied: the vertical move (`verticalMove`) and
  each (source, destination) pair of the thermal transfers, in the scan pass of
  `Simulation.advance` and in `PhasedWorker.apply` / `applyVerticalMove`.
- The displacement (destination minus source, in whole cells) is credited to the
  chunk of the destination cell. A steam column push (steam rising through a
  liquid column moves the liquid above the steam into the first empty cell above
  the column) under the scan schedule is recorded as one move of the column
  depth, credited to the chunk of the destination cell, and can saturate the
  clamp. Under
  the phased schedule the steam reach limit (`PhasedChunkTable.maximumReach`,
  4 cells) turns a deeper column into the unrecorded swap fallback, so a
  recorded push is at most 3 cells.
- Per chunk, the mean is `(sum * 256) / count` per component, with Swift's
  truncating integer division, then clamped per component to
  `+-maximumMagnitudeQ8` (2048). A chunk without a recorded move has no entry.
- Phased workers keep private accumulators that `mergePhasedWorkers` adds to the
  simulation's. The accumulators are integer sums, so the field does not depend
  on the worker count or the order of the passes. The scan and the phased
  schedule can differ where their material passes differ (see the steam column
  push above).
- Recording is observation only: it draws no random numbers, changes no write
  order and no cell state.

### 4.3 Query behavior

| Input | Output |
|-------|--------|
| Position holding a liquid, in a chunk with a flow entry | That chunk's `FlowVelocity` |
| Position holding a liquid, in a chunk without an entry | `FlowVelocity.zero` |
| Position holding a non-liquid or empty cell | `FlowVelocity.zero` |
| Position outside the coordinate bounds | `FlowVelocity.zero` (no throw) |

The lookup is a binary search over the sorted array.

### 4.4 Lifecycle

- `advance()` clears the field right after its tick-overflow guard and publishes
  the recorded field when the material pass completes. A throwing `advance()`
  changes nothing.
- Flows restored from a save persist, unchanged, until the first completed
  `advance()` after the restore.
- Evicting a resident chunk drops its entry.
- Consumers read the field from the immutable `SimulationSnapshot` of a completed
  tick, so a query never sees a half-recorded tick.

### 4.5 Presence in Snapshot / Save / Digest

| Artifact | Included? | Notes |
|----------|-----------|-------|
| `SimulationSnapshot.chunkFlows` | yes | Sorted array, copied from the simulation without re-sorting. |
| `SimulationSnapshot.digest` | yes, digest v21 | Appended after the rigid-body block: a count word, then per entry in (chunkY, chunkX) order the x word, the y word, dx and dy as two little-endian bytes each. See `snapshots-digest.md`. |
| Persisted digests (`computeV4Digest`, run decode) | yes | The same block is the last thing hashed. |
| Beacon v1, Cave Run v3, run v7, streamed-world NRSW v4 | yes | Every format that restores a `Simulation` stores the flow block, so a restored session continues with the digests of a never-saved run unless the character was saved mid-push ([4.8](#48-character-coupling)). See `save-format.md`. |

The flow field is saved because the first completed tick after a restore
publishes a digest that includes it, and because a restored session must report
the same flows as the session that was saved. The save formats reject every
older digest version (the digest change leaves `rulesVersion` as it was because the rules are unchanged).

### 4.6 Not recorded

- The steam swap fallback in `SteamBehavior`: steam swaps with the liquid above
  only when it cannot displace it. The action's only transfer has steam as the
  moved material, so no liquid pair exists. Recording it would need a transfer
  that also copies motion state, or a new action field.
- Explosions.
- Debris.
- Rigid bodies.
- Command writes (painting, digging, spells).

A test pins the steam swap fallback as unrecorded.

### 4.7 Material.isLiquid

`Material.isLiquid` is `properties.phase == .liquid`. The seven liquids are
water, oil, lava, acid, blood, slime and magicLiquid. Steam, fire and pitch are
not liquids. The character push ([4.8](#48-character-coupling)) reads the field through this check; no
`hasFlowVelocity` flag exists.

### 4.8 Character coupling

`FixtureCharacter.advance` pushes the character with the chunk flow. The push is
the field's only consumer; no material rule reads it.

- **Rule.** While the character is airborne (the tick a jump fires counts) and
  the cell at its body centre, `(position.x + width / 2, position.y + height / 2)`,
  holds a liquid, `snapshot.liquidVelocity(at:)` of that cell drives the push.
  Grounded, a non-liquid centre cell and a chunk without a flow entry give zero
  flow and reset the carry.
- **Constants.** The drag is a quarter of the flow per axis
  (`FixtureCharacter.liquidDragFactorQ8` = 64 of 256), clamped to
  `maxLiquidPush` = 4 quarter-cells (1 cell) per tick. A liquid moves at most
  one cell per tick, so a chunk mean rarely exceeds 256 Q8 and the push is
  usually a fraction of a cell per tick.
- **Carry.** The character has no horizontal velocity, so the push moves its
  position through two Q8 carries. `liquidRemainderXQ8` releases whole cells
  (256 = 1 cell), one cell at a time through the blocked check and without
  step-up; a blocked cell stops the push and zeroes the carry. `liquidRemainderYQ8`
  releases whole quarter-cells (64 = 1 quarter-cell) into `verticalRemainder`.
  A tick with zero drag on an axis resets that axis's carry. The carry truncates
  toward zero, so opposite flows cancel exactly.
- **Vertical speed.** The push never writes `verticalVelocity`, so
  `impactVelocity`, `lastLandingImpactVelocity` and the safe-speed rule are
  unchanged. `lastLandingFallDistance` counts the cells actually moved, push
  included. At safe speed `fallStartY` follows the character, so a push in that
  phase moves where the counted fall starts: a downward push shortens the count,
  an upward push lengthens it. In a fast fall `fallStartY` is fixed and the count
  ends at the landing cell, so the push makes the character land sooner but
  leaves the counted distance alone, unless it carries the character sideways
  over a different floor. Fall damage follows the distance.
- **Order.** The push runs after walking and step-up and before the vertical move,
  so one tick can move the character two cells sideways. `CaveRun` and
  `BeaconRun` advance the character after the material tick and read the tick
  that just completed. `StreamedRun` advances the character before the world
  tick and reads the previous completed tick, so its push lags the flow by one
  tick, as all its character physics do. A movement-blocking status zeroes the
  input but not the push, as with gravity.
- **Determinism.** The rule reads only the snapshot argument, draws no random
  number and uses integers. The flow is computed after the serial merge, so it
  does not depend on the worker count.
- **Not saved.** The carry (`liquidRemainderXQ8`, `liquidRemainderYQ8`) is not
  saved. A run restored while the character is airborne in a flowing liquid
  restarts it at 0, so it trails or leads the never-saved run by under 1 cell
  horizontally and under 1 qc vertically, and its digests diverge from there
  (the jump-buffer precedent). The whole quarter-cells already released live in
  `verticalRemainder`, which is saved. The streamed save validator compares a
  restored character with the carry cleared.
- **Rules version.** The push is rules version 29; saves recorded under 28 are
  rejected.
- **Caveat.** The sample is one chunk of 64 x 64 cells, so the push is blocky: a
  channel narrower than the chunk gets the mean of every liquid move in it, and
  the character feels the same push anywhere in the chunk's liquid.

---

## 5. Verification

| Property | Test |
|----------|------|
| Mean, truncation, clamp, bounds | `FlowVelocityTests` |
| Recording at every move site, destination credit, worker-count independence, query behavior, lifecycle, not-recorded cases | `ChunkFlowFieldTests` |
| Save and restore in every format, flow-only digest difference, rejection of invalid blocks | `ChunkFlowSaveTests`, `StreamedRunCodecTests`, `SaveCodecTests` |
| Character push | `CharacterLiquidCouplingTests` |

---

## 6. Risks

| Risk | Detection | Response |
|------|-----------|----------|
| Chunk resolution (64 x 64 cells) feels blocky in narrow channels | the `liquid-current-carry` showcase and playtest | A per-cell field (Design A) can refine it; the chunk field stays as the fallback |
| Phased merge computes a different field per worker count | `PhasedScheduleTests` and the phased replay gate compare digests across workers 1, 2 and 4 | The accumulators are integer sums; a mismatch is a recording bug, not a reason to relax the gate |
| Cross-device determinism | Not verified (PLAN.md); session digests are for golden replays within one build | Not relied on for saves |
