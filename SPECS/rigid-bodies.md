# Rigid Body Entities — Architecture Spec (First Slice)

**Goal:** `rigid-bodies` | **Track:** `noita` | **Areas:** `physics, sim-rules` | **Priority:** 45  
**Worktree:** `/Users/nora/Noirpx-worktrees/rigid-bodies` (branch `agent/rigid-bodies`)

---

## 1. File Impact List

### New Files
| Path | Purpose |
|------|---------|
| `Sources/SimulationCore/Entities/RigidBodyEntity.swift` | Entity struct (state + advance) |
| `Sources/SimulationCore/Entities/RigidBodySnapshot.swift` | Presentation-only snapshot (excluded from digest) |
| `Tests/SimulationCoreTests/RigidBodyEntityTests.swift` | Unit + deterministic replay tests |
| `Tests/SimulationCoreTests/SimulationRigidBodyTests.swift` | Integration tests via Simulation |
| `docs/interfaces/rigid-bodies.md` | Interface contract (indexed from INTERFACES.md) |

### Changed Files
| Path | Changes |
|------|---------|
| `Sources/SimulationCore/Session/Simulation.swift` | Add `rigidBodies`, `nextRigidBodyId`; `advanceRigidBodies` pass; command handling; snapshot |
| `Sources/SimulationCore/Session/SimulationCommand.swift` | Extend with `RigidBodyCommand` kind / payload variants |
| `Sources/SimulationCore/Session/SimulationSnapshot.swift` | Add `rigidBodies: [RigidBodySnapshot]`; bump `digestVersion: 15 → 16` |
| `Sources/SimulationCore/Persistence/SaveCodec.swift` | Update `rulesVersion: 9 → 10` (command queue shape change); `digestVersion` derives from snapshot |
| `docs/interfaces/snapshots-digest.md` | Document v16 digest layout (rigid bodies excluded) |
| `docs/interfaces/core-grid-commands.md` | Document new rigid-body command semantics |
| `INTERFACES.md` | Index `rigid-bodies.md` |

---

## 2. Data Structures & Contracts

### 2.1 RigidBodyEntity

```swift
/// A rigid body with AABB collision, linear/angular motion, and gravity.
/// Deterministic: all math in FixedPoint (Q8), no floating point.
public struct RigidBodyEntity: Equatable, Sendable {
    public let id: UInt64
    /// Axis-aligned bounding box in cell coordinates (inclusive, local to position).
    /// E.g., width=3 height=2 covers cells (x..x+2, y..y+1) when position is at cell origin.
    public let width: UInt8
    public let height: UInt8
    /// Center position in Q8. Integer part = cell coordinate of box origin (min x, min y).
    public var position: FixedPoint
    public var velocity: FixedPoint
    /// Orientation in Q8 radians (0 = 0, 256 = 2π). Stored but NOT integrated this slice.
    public var angle: FixedPoint
    /// Angular velocity in Q8 radians/tick. Stored but NOT integrated this slice.
    public var angularVelocity: FixedPoint
    /// Mass in Q8 (256 = 1.0). Used for impulse response.
    public let mass: UInt16
    /// Restitution (bounciness) in Q8 (0 = inelastic, 256 = perfectly elastic).
    public let restitution: UInt8
    /// Ticks until auto-despawn (0 = infinite). For debris-like cleanup.
    public var lifetimeTicks: UInt16
    public private(set) var age: UInt16 = 0

    public init(
        id: UInt64,
        width: UInt8,
        height: UInt8,
        position: FixedPoint,
        velocity: FixedPoint = .zero,
        angle: FixedPoint = .zero,
        angularVelocity: FixedPoint = .zero,
        mass: UInt16 = 256,
        restitution: UInt8 = 128,
        lifetimeTicks: UInt16 = 0
    ) { ... }
}
```

### 2.2 RigidBodySnapshot

```swift
/// Presentation-only snapshot for rendering. Excluded from digest.
public struct RigidBodySnapshot: Equatable, Sendable {
    public let id: UInt64
    public let width: UInt8
    public let height: UInt8
    public let position: FixedPoint
    public let velocity: FixedPoint
    public let angle: FixedPoint
    public let angularVelocity: FixedPoint
    public init(from entity: RigidBodyEntity) { ... }
    /// AABB in world cell coordinates for frustum culling.
    public var aabb: CellRect { ... }
}
```

### 2.3 SimulationCommand Extension

`SimulationCommand` currently carries only per-cell material writes. We extend it with a `kind` field to carry rigid-body lifecycle without breaking existing enqueues.

```swift
public struct SimulationCommand: Equatable, Sendable {
    public let tick: UInt64
    public let position: CellPosition
    public let material: Material
    public let isSpellCommand: Bool

    // NEW: rigid-body command payload (used when kind != .material)
    public let kind: CommandKind
    public let rigidBodyId: UInt64          // for despawn/impulse
    public let rigidBodyAABB: CellRect?     // for spawn
    public let rigidBodyPosition: FixedPoint? // for spawn
    public let rigidBodyVelocity: FixedPoint? // for spawn/impulse
    public let rigidBodyAngle: FixedPoint?   // for spawn
    public let rigidBodyAngularVelocity: FixedPoint? // for spawn
    public let rigidBodyMass: UInt16?        // for spawn
    public let rigidBodyRestitution: UInt8?  // for spawn
    public let rigidBodyLifetime: UInt16?    // for spawn
    public let impulse: FixedPoint?          // for applyImpulse
    public let impulseWorldPoint: FixedPoint? // for applyImpulse (optional, defaults to COM)

    public enum CommandKind: UInt8, Equatable, Sendable {
        case material = 0
        case spawnRigidBody = 1
        case despawnRigidBody = 2
        case applyImpulseToRigidBody = 3
    }

    // Convenience initializers preserve existing material-command API
    public init(tick: UInt64, position: CellPosition, material: Material, isSpellCommand: Bool = false) {
        self.tick = tick
        self.position = position
        self.material = material
        self.isSpellCommand = isSpellCommand
        self.kind = .material
        self.rigidBodyId = 0
        self.rigidBodyAABB = nil
        self.rigidBodyPosition = nil
        self.rigidBodyVelocity = nil
        self.rigidBodyAngle = nil
        self.rigidBodyAngularVelocity = nil
        self.rigidBodyMass = nil
        self.rigidBodyRestitution = nil
        self.rigidBodyLifetime = nil
        self.impulse = nil
        self.impulseWorldPoint = nil
    }

    // New initializers for rigid-body commands
    public static func spawnRigidBody(
        tick: UInt64,
        id: UInt64,
        aabb: CellRect,
        position: FixedPoint,
        velocity: FixedPoint = .zero,
        angle: FixedPoint = .zero,
        angularVelocity: FixedPoint = .zero,
        mass: UInt16 = 256,
        restitution: UInt8 = 128,
        lifetimeTicks: UInt16 = 0
    ) -> SimulationCommand { ... }

    public static func despawnRigidBody(tick: UInt64, id: UInt64) -> SimulationCommand { ... }

    public static func applyImpulseToRigidBody(
        tick: UInt64,
        id: UInt64,
        impulse: FixedPoint,
        at worldPoint: FixedPoint? = nil
    ) -> SimulationCommand { ... }
}
```

> **Why not a separate queue?**  
> A single `TickCommandQueue` (tick → [SimulationCommand]) keeps ordering simple: all commands for tick *t* apply in enqueue order before the material pass. Rigid-body commands are just additional variants. This avoids a second queue, a second `maxCommandsPerTick` budget, and a second save-codec path. The `kind` field discriminates at apply time.

### 2.4 Simulation Additions

```swift
// Inside Simulation:
private var rigidBodies: [RigidBodyEntity] = []
private var nextRigidBodyId: UInt64 = 1

// Max bodies per tick (cap like debris). Tunable; 256 keeps worst-case bounded.
private static let maxRigidBodiesPerTick = 256

// In advance(), after advanceDebris:
mutating func advanceRigidBodies(tick: UInt64, moved: inout MovedTracker, activeChunks: ChunkRegion?) -> [CellPosition]
```

### 2.5 Snapshot & Digest

```swift
// SimulationSnapshot
public let rigidBodies: [RigidBodySnapshot]  // presentation-only, excluded from digest
public static let digestVersion: UInt64 = 16  // bump from 15
```

**Digest v16:** identical to v15 (chunks, materials, thermal) — rigid bodies are presentation-only, like projectiles/debris. Changing rigid body state does **not** change the material digest. This is intentional: rigid bodies are transient session state (like debris), not saved in the v1 format.

### 2.6 Save Codec

- `rulesVersion: 9 → 10` — command queue shape changed (new `CommandKind` variants). Old saves (rulesVersion 9) rejected with `SaveError.unsupportedRulesVersion(9)`.
- `digestVersion` derives from `SimulationSnapshot.digestVersion` (now 16) automatically.
- **No rigid body fields in save payload** — they are transient like debris. On load, rigid body array is empty; host must re-spawn via commands if desired.

---

## 3. Tick Ordering

```
advance():
  1. Increment tick
  2. Apply tickCommands (material + rigid-body) in enqueue order
  3. Material pass (chunk-row-band-major)
  4. Explosions (processPendingExplosions)
  5. Projectile pass
  6. Debris pass
  7. **Rigid body pass** (NEW)
  8. Publish tick, update lastBlastFlash, chunk sleep/wake
```

**Rigid body pass** (`advanceRigidBodies`):
- Iterate bodies sorted by `id` ascending (deterministic order)
- For each body: `body.advance(...)` → collects flash cells if any (for consistency)
- Cap at `maxRigidBodiesPerTick` (truncate by id order)
- Return flash cells (empty for now; reserved for future body-explosion flash)

---

## 4. Collision Algorithm

### 4.1 Swept AABB vs Grid (No Tunneling)

For each body, compute swept AABB from `position` to `position + velocity` (in Q8). Convert to cell-space:

```swift
let fromAABB = body.aabb(at: body.position)
let toAABB   = body.aabb(at: body.position &+ body.velocity)
```

If `fromAABB == toAABB` (no cell change), just integrate position, apply gravity, done.

Else: use **conservative advancement** with sub-stepping to prevent tunneling at high velocity:

```swift
// Max per-tick displacement in cells (Q8). Cap = 16 cells = 4096 Q8.
let maxDisplacement = 4096
let dx = abs(velocity.x), dy = abs(velocity.y)
let steps = max(1, (max(dx, dy) + maxDisplacement - 1) / maxDisplacement)
// Sub-step velocity per step
let stepV = FixedPoint(x: velocity.x / steps, y: velocity.y / steps)
```

For each sub-step:
1. `candidatePos = pos + stepV`
2. `candidateAABB = aabb(at: candidatePos)`
3. Query **blocking cells** in candidate AABB:
   - `Material.blocksCharacter == true` → solid, ice, sanctuaryWall, crystal, sand, pitch, gunpowder, gold
   - **Sand handling**: sand is a special "yielding" blocker (see 4.2)
4. If no blocking cells: `pos = candidatePos`, continue
5. If blocking: compute **minimum translation vector (MTV)** to push out of collision:
   - For each blocking cell, compute penetration on x and y
   - Choose axis with smaller penetration (tie-break: x then y)
   - `pos = pos ± MTV` (push out along chosen axis)
   - Zero velocity component along collision axis
   - Apply restitution: `velocity.axis = -velocity.axis * restitution / 256`
   - **Stop sub-stepping** for this tick (body comes to rest or slides)
6. After sub-steps: `body.position = pos`, `body.velocity = finalVelocity`

### 4.2 Sand Interaction (Yielding Blocker)

Sand (`Material.sand`) has `blocksCharacter == true` but behaves differently:

- When AABB overlaps sand: **displace sand sideways** using the same rules as `MaterialBehavior.destinations(for: .sand)` — attempt left/right, then up, then down.
- If displacement succeeds: sand moves, body continues (no velocity zeroing).
- If displacement fails (sand trapped): treat as solid blocker (MTV push-out, zero velocity).
- **Determinism**: displacement direction uses `nextRandom()` — but this consumes RNG. To preserve replay without changing RNG order:
  - Option A: use `blastRoll(at:, tick:, salt:)` with a rigid-body-specific salt (no RNG consumption). Preferred.
  - Option B: budget one `nextRandom()` per sand cell tested (documented, tested).

**Decision:** Use `blastRoll` with salt `0x7269676964426f64` ("rigidBody" in hex) — no RNG consumption, fully deterministic per body/tick/cell.

### 4.3 Gravity Integration

Per body per tick (after sub-step collision, before next tick):

```swift
if body.gravityFactor > 0 {  // default 256 (1.0 cell/tick²)
    body.velocity.y = body.velocity.y &- Int32(body.gravityFactor)
}
```

Gravity factor is a constant per body (like `ProjectileEntity.gravityFactor`). Default `256`.

### 4.4 Rotation (Deferred)

- `angle` and `angularVelocity` are stored, snapshotted, and included in `RigidBodySnapshot`.
- **No integration** this slice: `angle` and `angularVelocity` do not change during `advance`.
- Future slice `rigid-bodies-angular-collision` will integrate angle and compute angular impulse from off-center collisions.

---

## 5. Impulse Sources

### 5.1 Explosion Impulse

In `applyExplosion` (or `processPendingExplosions`), after destroying cells and spawning debris:

```swift
// For each rigid body whose AABB intersects blast radius (Chebyshev):
for body in rigidBodies where body.aabb(at: body.position).intersects(blastAABB) {
    // Impulse at body COM (center of AABB in world coords)
    let com = body.position &+ FixedPoint(x: Int32(body.width) << 7, y: Int32(body.height) << 7)
    let dir = com &- FixedPoint.fromCells(x: center.x, y: center.y)
    let dist2 = dir.x * dir.x + dir.y * dir.y
    if dist2 == 0 { continue }
    let dist = Int32(sqrt(Double(dist2)) / 256.0)  // cell distance, integer
    // Falloff: power / max(1, dist)
    let magnitude = Int32(power * 256) / Int32(max(1, dist))
    let impulse = FixedPoint(
        x: (dir.x * magnitude + dist / 2) / dist,
        y: (dir.y * magnitude + dist / 2) / dist
    )
    // Apply via command queue for next tick (or inline with same determinism)
    // Inline is simpler: just add to body.velocity here (sorted by body.id)
    body.velocity = body.velocity &+ impulse
}
```

**Determinism:** Bodies iterated in `id` order; `blastRoll` not used; math is pure integer. No RNG consumed.

### 5.2 Character Contact Impulse

`FixtureCharacter.advance(snapshot:)` is called by the host **after** `Simulation.advance()` publishes the snapshot. To apply impulse to bodies:

- Add `mutating func applyImpulseToRigidBodies(in simulation: inout Simulation)` method on `FixtureCharacter`.
- Called by host after character advance, before next tick.
- Iterates character AABB (5×9), checks overlap with each rigid body AABB.
- On overlap: computes impulse at contact point, applies to body via `simulation.enqueueCommand(.applyImpulseToRigidBody(...))` for **next tick** (so body advance sees it in deterministic order).
- Character receives equal opposite impulse (applied to its `verticalVelocity` / horizontal).

**Alternative (simpler for first slice):**  
Character does NOT push bodies in this slice. Body→character push is `rigid-bodies-character-push` follow-up. Explosion impulse **is** in scope per goal acceptance ("pushed by explosion"). Character contact impulse is also in scope per goal acceptance ("pushed by ... character contact").

**Decision:** Both in scope. Explosion inline in `applyExplosion`. Character contact via command enqueued for next tick (host calls `character.applyImpulseToRigidBodies(in: &sim)` after `character.advance(snapshot:)`).

---

## 6. Determinism Rules

1. **Body iteration order:** Always `rigidBodies.sorted { $0.id < $1.id }` in `advanceRigidBodies` and impulse application.
2. **RNG:** Zero `nextRandom()` calls in rigid body hot path. Sand displacement uses `blastRoll`. Explosion impulse uses pure math. Character impulse uses deterministic contact geometry.
3. **Fixed-point only:** All position, velocity, impulse math in `FixedPoint` (Q8 `Int32`). No `Float`/`Double` except `sqrt` for explosion distance — replaced with integer `isqrt` or precomputed table if needed. For now: `Int32(sqrt(Double(dist2)) / 256.0)` is deterministic on same arch; replace with integer sqrt if cross-arch matters.
4. **Sub-step count:** Determined by velocity magnitude, same for same inputs.
5. **Command queue:** Rigid-body commands enqueued by host at specific ticks; applied in enqueue order before material pass. No race with material commands.

---

## 7. Version Bumps

| Version | Value | Reason |
|---------|-------|--------|
| `SimulationSnapshot.digestVersion` | 15 → 16 | Snapshot shape changed (rigidBodies field added). Presentation-only, so material digest unchanged, but version bumped for protocol clarity. |
| `SaveCodec.rulesVersion` | 9 → 10 | Command queue schema changed (new `CommandKind` variants). Old saves rejected. |
| `SaveCodec.digestVersion` | derives from snapshot (16) | Auto-derived. |

**No `rulesVersion` bump for body state itself** — bodies not saved.

---

## 8. Test Plan

### 8.1 Unit Tests (`RigidBodyEntityTests.swift`)

| Test | Assertion |
|------|-----------|
| `testSpawnPlacesBodyAtPositionWithAABB` | `body.aabb(at: pos)` matches expected `CellRect` |
| `testGravityIntegratesVelocity` | `velocity.y` decreases by `gravityFactor` per tick |
| `testVelocityIntegratesPosition` | `position += velocity` in Q8 |
| `testSweptAABBNoCollision` | Body moves freely in empty space |
| `testSweptAABBCollisionWithSolid` | Body stops at solid wall, velocity.x zeroed, restitution applied |
| `testSweptAABBSubStepPreventsTunneling` | Fast body (16 cells/tick) does not tunnel through 1-cell wall |
| `testSandDisplacementYields` | Body pushes sand aside when space available |
| `testSandDisplacementBlockedActsAsSolid` | Trapped sand stops body like solid |
| `testExplosionImpulseRadial` | Body in blast radius gets velocity away from center |
| `testExplosionImpulseOutsideRadiusUnaffected` | Body outside blast radius velocity unchanged |
| `testDespawnRemovesBody` | Body removed after despawn command |

### 8.2 Integration Tests (`SimulationRigidBodyTests.swift`)

| Test | Assertion |
|------|-----------|
| `testSpawnFallLandStack` | 3 bodies spawned at different heights fall, land on solid floor, stack without interpenetration (assert every box cell non-blocking) |
| `testDeterministicReplayAcrossSeeds` | Same seed + commands × 10 seeds = bit-identical final body positions/velocities |
| `testDeterministicReplaySameSeedTwoRuns` | Two `Simulation` instances same seed/commands → identical `rigidBodies` arrays at tick N |
| `testSnapshotIncludesRigidBodies` | `simulation.snapshot().rigidBodies` matches live bodies |
| `testDigestExcludesRigidBodies` | Two snapshots differing only in rigid body positions have **equal** digests |
| `testCommandQueueSpawnDespawn` | Enqueue spawn at tick 5, despawn at tick 10 → body exists ticks 5–9 only |
| `testMaxBodiesPerTickCap` | Spawn 300 bodies → only 256 advance per tick |
| `testCharacterContactImpulse` | Character overlaps body → body receives impulse next tick |

### 8.3 Acceptance Commands

```bash
# Default tier (must pass, ≤ 3s per test)
swift test --parallel -c release --filter RigidBody
swift test --parallel -c release --filter SimulationRigidBody

# Full suite
swift test --parallel -c release

# Slow tier (exhaustive seeds)
NOIRPX_SLOW_TESTS=1 swift test --parallel -c release --filter RigidBody
NOIRPX_SLOW_TESTS=1 swift test --parallel -c release --filter SimulationRigidBody

# Checks
scripts/checks.sh /Users/nora/Noirpx-worktrees/rigid-bodies --quick

# Build + launch
xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath DerivedData/mac \
  CODE_SIGNING_ALLOWED=NO build
```

---

## 9. Risks & Mitigations

| Risk | Mitigation |
|------|------------|
| Tunneling at high velocity | Sub-stepping with cap 16 cells/tick; test verifies 16-cell wall |
| RNG divergence from sand displacement | Use `blastRoll` (no RNG consumption); document salt |
| Command queue bloat | Reuse `SimulationCommand` with `kind`; no new queue; `maxSpellCommandsPerTick` budget unchanged (rigid commands are not spells) |
| Digest version confusion | Document: rigid bodies excluded from digest; v16 == v15 for material digest; only snapshot shape changed |
| Save rejection for old saves | Intentional: `rulesVersion 9 → 10`; old saves throw `unsupportedRulesVersion(9)`; host handles migration |
| iOS perf: 256 bodies × 64 cells AABB scan | Cap is conservative; profile later; active-chunk culling is follow-up |
| Character impulse timing | Apply next tick via command queue; test verifies one-tick latency |

---

## 10. Open Questions (Decide Before Implementation)

1. **Integer sqrt for explosion distance?** Current `Double` sqrt is deterministic on Apple Silicon but not guaranteed cross-arch. Use `isqrt` (integer square root) or precomputed table for distances ≤ 100 cells.

2. **Sand displacement determinism across chunks?** `blastRoll` uses position + tick + salt — deterministic regardless of chunk loading order. ✓

3. **Body vs body collision?** Out of scope this slice (no stacking resolution beyond resting). Bodies can overlap if pushed into each other. Follow-up: `rigid-body-body-collision`.

4. **Lifetime/despawn auto-cleanup?** `lifetimeTicks` decrements in `advance`; when 0, body removed. Test this.

5. **Gravity factor per body or global?** Per body (like projectiles). Default 256.

---

## 11. Follow-Up Goals (Filed Separately)

- `rigid-bodies-angular-collision` — rotation integration, angular impulse, friction
- `rigid-bodies-character-push` — bodies push character/creatures (equal opposite impulse)
- `rigid-bodies-compound-shapes` — multiple AABBs per body
- `rigid-bodies-renderer` — Metal draw pass for `RigidBodySnapshot`
- `rigid-bodies-active-culling` — `activeChunks` culling for body advance
- `rigid-bodies-body-collision` — body-vs-body resolution (stacking, sliding)

---

**Spec Status:** Ready for Architect Review → Implementation.