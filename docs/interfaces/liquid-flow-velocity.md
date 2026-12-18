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
| Snapshot publication (includes motion) | `Sources/SimulationCore/Session/SimulationSnapshot.swift` | 112–121, 169–172 | `motionState(at:)` lookup; digest v20 hashes both arrays per cell |
| ChunkSnapshot storage | `Sources/SimulationCore/World/ChunkSnapshot.swift` | 6–17, 39–47 | COW arrays for `velocityYQ8`, `travelRemainderQ8` |

### 1.2 What Exists Today

- **Vertical motion only**: `velocityYQ8` (signed Q8 cells/tick) and `travelRemainderQ8` carry sub-cell travel between ticks.
- **No horizontal velocity**: `material-horizontal-velocity` (Goals/Todo/material-horizontal-velocity.md) plans to add `velocityXQ8` and `travelRemainderXQ8` for sand/water, with air drag and hard cap 2048 Q8.
- **Liquid movement is discrete per tick**: water chooses from destinations (down, diag, horizontal) via `LiquidMovementBehavior.destinations()`. The *actual* move is a cell swap or vertical move of N steps (from `MaterialVelocityResolver`). No persistent flow vector is stored or published.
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
| **Snapshot/save/digest** | New arrays in `ChunkSnapshot` → `SimulationSnapshot` → digest. Requires `digestVersion` bump (v21). Save format: `SaveCodec.isValidMotion` must allow liquids to carry flow velocity (currently rejects non-zero on water). `rulesVersion` bump. Migration: reject old saves (per policy). |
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
| **Snapshot/save/digest** | Same impact as Design A (new fields in `MaterialMotionState`, `ChunkSnapshot`, digest v21, save `rulesVersion` bump). |
| **Chunk dirty tracking** | Same — writing motion state marks dirty. |
| **Parallel chunk stepping** | Same — workers write disjoint cells. |
| **Semantic difference** | This is *persistent flow state* (like vertical velocity), not per-tick displacement. Better for "flowing river" feel; worse for "splash pushed me once". |

---

### Design C — Coarse Per-Chunk Flow Field (Snapshot-Derived) ✅ **CHOSEN**

**Mechanism:** No per-cell storage. After `advance()`, compute one `ChunkFlow { vx: Int16, vy: Int16 }` per dirty chunk by summing liquid displacements (recorded at each move-application site during the pass). Store in a `chunkFlows: [ChunkPosition: ChunkFlow]` map on `Simulation`. `SimulationSnapshot` publishes this map. `liquidVelocity(at:)` returns the chunk's flow (or (0,0) if no chunk/flow). Consumers see piecewise-constant field.

| Criterion | Assessment |
|-----------|------------|
| **Determinism** | ✅ Computed from deterministic displacements recorded at move sites. Must be computed *after* material pass, before snapshot. Phased merge is serial → single thread computes. Worker-count independent (disjoint tiles, order-independent sums). |
| **Per-tick cost** | ✅ Minimal: iterate dirty chunks (≤ active chunks), sum recorded displacements. ~250 iterations/tick. Negligible CPU. Recording adds O(moving cells) integer adds at move sites (already visited). |
| **Memory** | ✅ Tiny: 1 × 4 B × active chunks. ~1 KB for 250 chunks. |
| **Snapshot/save/digest** | ⚠️ New field in `SimulationSnapshot` (not `ChunkSnapshot`). Digest must include chunk flows → v21. Save: not persisted (transient like `blastFlash`/`projectiles`). Flow is derived from material state; a save/restore replays the same material moves → same flow. Avoids `SaveCodec` migration and `rulesVersion` bump. |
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
| **Snapshot/save/digest** | ✅ Zero change — already in snapshot/digest v20. |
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
| **Snapshot/save/digest** | Transient field in `SimulationSnapshot` (like `blastFlash`, `projectiles`). Digest v21 includes chunk flows for replay verification. **Not saved** — flow is derived from material state; a save/restore replays the same material moves → same flow. Flow recomputed deterministically on each tick; load→advance reproduces identical flow and matching digest v21. Avoids `SaveCodec` migration and `rulesVersion` bump. |
| **Chunk dirty tracking** | Zero impact — no per-cell writes. |
| **Parallel chunk stepping** | Trivial: single-threaded after phased merge. |
| **Query resolution** | 64×64 chunk granularity. Character spans ~10 cells → samples 1–4 chunks. Acceptable for "river pushes you" feel; Noita's feel comes from *any* push, not per-pixel precision. Can refine later if needed (Design A as follow-up). |
| **Mid-tick staleness** | Not an issue: consumers query `SimulationSnapshot` (published after tick). `CaveRun` flow: `advance()` → `snapshot` → `FixtureCharacter.advance(snapshot)`. |

### Risks accepted

- Coarse resolution may feel "blocky" in narrow channels. Mitigation: if playtest shows issue, Design A follow-up adds per-cell refinement.
- Transient field means digest v21 is computed from recomputed flow; load→advance reproduces identical flow and matching digest. Per PLAN.md §414–415, cross-device determinism is unverified and not relied on for saves; session digests are for golden replays *within* a run.

---

## 4. Query Contract

### 4.1 Signature

```swift
// In SimulationCore, on SimulationSnapshot
public func liquidVelocity(at position: CellPosition) -> FlowVelocity
```

```swift
// Shared type (SimulationCore/World/FlowVelocity.swift)
// Distinct from audio's CellVelocity (Int8 cells/tick in SimulationCore/Session/CellVelocity.swift)
// FlowVelocity uses Q8 (Int16) for sub-cell precision; cap 2048 Q8 fits in Int16.
public struct FlowVelocity: Equatable, Sendable {
    public var dx: Int16  // Q8 cells/tick, signed
    public var dy: Int16  // Q8 cells/tick, signed
    public static let zero = FlowVelocity(dx: 0, dy: 0)
}
```

### 4.2 Behavior

| Input | Output |
|-------|--------|
| Position with liquid material (via `material.isLiquid`) in a chunk that has a computed flow | That chunk's mean displacement of moved liquid cells this tick, as `FlowVelocity` (Q8, clamped to Int16) |
| Position with non-liquid material, or empty, or chunk without flow entry | `FlowVelocity.zero` |
| Position out of coordinate bounds | Throws `SimulationError.positionOutOfBounds` (consistent with `material(at:)`) |

### 4.3 Ownership and Layer

- **Owning layer:** `SimulationCore` — `Simulation` computes flow during `advance()`, stores in `chunkFlows: [ChunkPosition: ChunkFlow]`, publishes via `SimulationSnapshot`.
- **Map lifecycle:** The `chunkFlows` map is **cleared at the start of each `advance()`**. Only chunks with liquid movement that tick receive an entry. `liquidVelocity` returns zero for chunks without an entry.
- **Consumers:** `CaveRun` (character), rigid bodies, creatures, audio — all read from `SimulationSnapshot` (immutable, `Sendable`).
- **Not on `Simulation` (mutable)** — only on snapshot. Prevents mid-tick mutation and ensures consumers see completed-tick state.

### 4.4 Presence in Snapshot / Save / Digest

| Artifact | Included? | Notes |
|----------|-----------|-------|
| `SimulationSnapshot` | ✅ New field `chunkFlows: [ChunkPosition: ChunkFlow]` | `ChunkFlow { vx: Int16, vy: Int16 }` in Q8. Sorted by chunk position (chunkY, then chunkX) for determinism. |
| `SimulationSnapshot.digest` | ✅ Digest version 21 | After v20's rigid bodies. Hash each chunk's flow (vx, vy as Int16 little-endian) in sorted chunk order. |
| Cave Run save (`SaveCodec`) | ❌ Not saved | Transient like `blastFlash`/`projectiles`. Replay from save re-simulates → same flow. Flow recomputed deterministically on each tick; load→advance reproduces identical flow and matching digest v21. |
| `SimulationSnapshot.IncrementalChunks` | ✅ Only dirty chunks' flows | `dirty` array includes `ChunkSnapshot`; flow map is separate. Could embed in `ChunkSnapshot` but separate keeps `ChunkSnapshot` pure. |

### 4.5 Material.isLiquid Flag

- **Canonical property:** `Material.isLiquid: Bool` (to be added by `liquid-chunk-flow-field`). The query returns zero for non-liquids by checking `material(at:).isLiquid`.
- The liquid set is: `.water, .lava, .blood, .slime, .oil, .acid, .steam, .magicLiquid` (8 materials).
- `character-liquid-coupling`'s Scope expected `Material.hasFlowVelocity` — this is replaced by the `isLiquid` check in the query implementation.

---

## 5. Follow-Up Goals

### Goal 1: `Goals/Planning/liquid-chunk-flow-field.md`

```markdown
---
id: liquid-chunk-flow-field
title: Coarse per-chunk liquid flow field for snapshot consumers
status: planning
priority: 28
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [sim-engine]
runner: claude
---

## Why

`character-liquid-coupling`, rigid bodies, creatures, and audio need a read-only liquid flow velocity query. The design spike (`liquid-flow-velocity-exploration`) chose a coarse per-chunk flow field derived from per-tick liquid displacements, published in `SimulationSnapshot`, included in digest v21, not saved. This goal implements it.

## Scope

- Add `FlowVelocity { dx: Int16, dy: Int16 }` (Q8, cap 2048) and `chunkFlows: [ChunkPosition: FlowVelocity]` to `Simulation`.
- Add `Material.isLiquid: Bool` (canonical property for the 8 liquid materials).
- During `advance()`, after material pass (scan or phased merge), compute flow per dirty chunk:
  - **Recording mechanism**: At each move-application site (`set()` for horizontal/swap moves, `applyVerticalMove` for vertical moves) in both scan and phased passes, record the cell's displacement `(dx, dy)` in Q8 into a per-chunk accumulator (thread-local in phased, per-chunk arrays in scan).
  - **Aggregation**: Mean displacement of *moved liquid cells* in the chunk this tick, in Q8, clamped to Int16. (Sum of displacements ÷ count of moved liquid cells; if zero moved cells, no entry.)
  - **Map lifecycle**: Clear `chunkFlows` at the start of `advance()`. Only chunks with ≥1 moved liquid cell get an entry.
  - Phased: worker-local accumulators merged during serial `mergePhasedWorkers` (order-independent sums → worker-count digest independence per PLAN.md §408–410).
- Publish in `SimulationSnapshot.chunkFlows` (sorted by chunk position: chunkY then chunkX).
- Add `SimulationSnapshot.liquidVelocity(at:)` returning chunk's mean flow for liquid cells, zero otherwise.
- Extend `SimulationSnapshot.digest` to v21: append chunk flows after rigid bodies (hashed in sorted chunk order).
- Update `docs/interfaces/snapshots-digest.md` with v21 layout.
- No `SaveCodec` changes (transient field).

## Acceptance

- `SimulationSnapshot.liquidVelocity(at:)` returns non-zero for flowing water/lava in manual test.
- Mean displacement matches manual calculation in controlled scenario (e.g., 10 moving water cells in chunk with known displacements).
- Digest v21: two runs with same seed/inputs produce byte-identical digests across worker counts (1, 2, 4, 8).
- `SimBenchmark` p95 tick ≤ 8 ms on M3 Release (no regression vs baseline).
- `SaveCodec` encodes/decodes without `chunkFlows`; load → advance → digest matches pre-save run's next tick.
- Unit test: `liquidVelocity(at:)` zero for sand, non-zero for water in a flowing channel scenario.
- No changes to `ChunkSnapshot` or per-cell storage.

## Result
```

---

## 6. Character-Liquid-Coupling Update

**File:** `Goals/Todo/character-liquid-coupling.md`

### Changes to frontmatter:

```diff
-depends: [material-reactions, liquid-flow-velocity-exploration]
+depends: [liquid-chunk-flow-field]
-blocked-by: [material-reactions]
+blocked-by: [liquid-chunk-flow-field]
```

### Changes to Why (lines 17-20):

```diff
-Noita's liquids have velocity fields that push the player. This couples character movement to the material simulation's flow dynamics. Requires a liquid flow-velocity query per cell. `material-reactions` (merged)
-did not provide one and nothing on `main` exposes liquid flow yet;
-`liquid-flow-velocity-exploration` designs it and writes the goal(s) that
-implement it, which this goal will depend on.
+Noita's liquids have velocity fields that push the player. This couples character movement to the material simulation's flow dynamics. Requires a liquid flow-velocity query per cell.
+`liquid-chunk-flow-field` implements the per-chunk flow field and the `SimulationSnapshot.liquidVelocity(at:)` query.
+This goal depends on it.
```

### Changes to Scope → Simulation Interface (lines 26-29):

```diff
 ### Simulation Interface
 - New query: `Simulation.liquidVelocity(at: CellPosition) -> FixedPoint` (Q8 cells/tick)
 - Returns (0, 0) for non-liquid cells; for liquids, returns flow velocity from material step
 - Only active for materials with `Material.hasFlowVelocity == true` (water, lava, blood, slime, oil, acid, steam, magicLiquid)
+### Simulation Interface
+ - New query: `SimulationSnapshot.liquidVelocity(at: CellPosition) -> FlowVelocity` (Q8 cells/tick)
+ - Returns (0, 0) for non-liquid cells; for liquids, returns mean displacement of moved liquid cells in the chunk this tick
+ - Active for liquid materials: water, lava, blood, slime, oil, acid, steam, magicLiquid (via `material.isLiquid`, no `hasFlowVelocity` flag)
```

---

## 7. Design Note Path

This document: `docs/interfaces/liquid-flow-velocity.md`

(Following the existing interface-contract convention in `docs/interfaces/` alongside `core-grid-commands.md`, `world-streaming.md`, `snapshots-digest.md`.)

---

## 8. Verification Plan

| Acceptance Criterion | Verification Method |
|---------------------|---------------------|
| Design note in `docs/` with current liquid mapping, ≥3 candidates, chosen design, query contract | Read `docs/interfaces/liquid-flow-velocity.md`; verify file:line citations for current liquid movement |
| Follow-up goal(s) in `Goals/Planning/` with Why, Scope, Acceptance, priority, areas | `cat Goals/Planning/liquid-chunk-flow-field.md` — check frontmatter and sections |
| `character-liquid-coupling` depends/blocked-by/Scope updated | `git diff Goals/Todo/character-liquid-coupling.md` — verify `depends: [liquid-chunk-flow-field]`, `blocked-by: [liquid-chunk-flow-field]`, Scope references `SimulationSnapshot.liquidVelocity` and liquid material set |
| No `Sources/` changes | `git status` — only `docs/` and `Goals/` modified |
| PLAN.md budget lines cited in cost comparison | Design note cites PLAN.md §135–139 (8 ms p95), §168 (baseline tick times), §205–211 (acting-cell budget), §408–410 (phased digest independence) |

**Reviewer checks:**
1. `grep -r "liquidVelocity" Sources/` → no hits (not implemented)
2. `git diff --name-only` → only `docs/interfaces/liquid-flow-velocity.md`, `Goals/Planning/liquid-chunk-flow-field.md`, `Goals/Todo/character-liquid-coupling.md`
3. Design note contains file:line citations for all "Current Liquid Movement" claims
4. Design note compares ≥3 designs with table covering all 6 criteria
5. Follow-up goal has valid frontmatter (id, priority, complexity, track, depends, areas)
6. `character-liquid-coupling` no longer references `material-reactions` or `hasFlowVelocity`
7. `FlowVelocity` (not `CellVelocity`) used everywhere; `Material.isLiquid` referenced
8. Aggregation = mean displacement of moved liquid cells; map cleared each tick; recording at move sites
9. `IncrementalChunks` naming correct

---

## 9. Risks and Rollback

| Risk | Detection | Rollback |
|------|-----------|----------|
| Coarse chunk flow feels bad in playtest | `character-liquid-coupling` implementation reveals blocky push | Design A follow-up goal (`liquid-per-cell-flow-field`) adds per-cell refinement; chunk flow stays as fallback |
| Digest v21 breaks golden replays | `PhasedScheduleTests` / `SimBenchmark --phased` digest mismatch | Revert digest to v20; keep flow field transient (not in digest) — but then replay verification loses flow. Acceptable per "no cross-device determinism". |
| Save/load → advance digest diverges | `SaveCodecTests` round-trip test fails | Ensure flow field is truly transient (not in save); re-simulate produces same flow. If not, bug in flow computation — fix, not rollback. |
| Phased merge computes different flow per worker count | `PhasedScheduleTests` compares digests across worker counts | Flow computation must run *after* serial merge (single-threaded). Recording at move sites is order-independent (sums). Verify in `commitPhasedTable` → `advance` flow computation. |
| `liquidVelocity(at:)` called mid-tick by mistake | Audit: only `CaveRun` calls it on `snapshot` after `advance()` | Architecture enforces: snapshot published after tick; consumers read snapshot. No mid-tick access. |
| Stale flow in stopped-liquid chunks | Character pushed through still water | Map cleared each `advance()`; only chunks with moved liquid cells get entries. |

---

## 10. Blocking Questions

None. All assumptions are defensible:

- **Assumption:** Transient flow field (not saved) is acceptable because replay from save re-simulates identically. *If wrong*, follow-up goal adds save persistence with `rulesVersion` bump.
- **Assumption:** Chunk granularity (64×64) is sufficient for character push feel. *If wrong*, Design A follow-up refines.
- **Assumption:** `material-horizontal-velocity` (priority 26) is not a prerequisite — chunk flow uses per-tick displacement, not persistent horizontal velocity. *If horizontal velocity lands first*, Design D becomes viable and this spike's follow-up can switch to it. No conflict.
- **Assumption:** Mean displacement (not sum) is the correct aggregation for consumer push feel. *If sum is needed*, `character-liquid-coupling` can multiply by count, but mean is more stable and matches "current pushes you" intuition.
