# Rigid Body Entities Interface

## Overview

Rigid bodies are authoritative simulation entities with axis-aligned bounding boxes that interact with the material grid. They fall under gravity, collide with solid/sand cells without interpenetration, and receive impulses from explosions and character contact. Created and removed only via explicit tick-indexed simulation commands.

## RigidBodyEntity

```swift
public struct RigidBodyEntity: Equatable, Sendable {
    public let id: UInt64
    public let width: UInt8          // cells, 1...64
    public let height: UInt8         // cells, 1...64
    public var position: FixedPoint  // Q8, box origin (min x, min y)
    public var velocity: FixedPoint  // Q8 cells/tick
    public var angle: FixedPoint     // Q8 radians (stored, not integrated this slice)
    public var angularVelocity: FixedPoint // Q8 radians/tick (stored, not integrated this slice)
    public let mass: UInt16          // Q8 (256 = 1.0), constant per body
    public let restitution: UInt8    // Q8 (0 = inelastic, 256 = perfectly elastic)
    public var lifetimeTicks: UInt16 // 0 = infinite, else auto-despawn
    public private(set) var age: UInt16 = 0
}
```

**Invariants:**
- `width`, `height` ∈ [1, 64] cells
- `mass` > 0 (0 reserved for future static bodies)
- `position` within `Simulation.coordinateBounds` (±1,000,000 cells)
- Array `Simulation.rigidBodies` always sorted by `id` ascending

## RigidBodyCommand

Separate tick-indexed command queue, parallel to `SimulationCommand`. Applied in command phase after material commands, before material pass.

```swift
public enum RigidBodyCommand: Equatable, Sendable {
    case spawn(
        id: UInt64,
        width: UInt8,
        height: UInt8,
        position: FixedPoint,
        velocity: FixedPoint,
        angle: FixedPoint,
        mass: UInt16,
        restitution: UInt8,
        lifetimeTicks: UInt16
    )
    case remove(id: UInt64)
    case applyImpulse(id: UInt64, impulse: FixedPoint, worldPoint: FixedPoint)
}
```

**Enqueue via:**
```swift
public mutating func enqueueEntityCommand(_ command: RigidBodyCommand, forTick tick: UInt64) throws
```

**Validation at enqueue:**
- `tick > currentTick` else `SimulationError.commandTickNotInFuture`
- Spawn: box (position + width/height) must lie within `coordinateBounds`
- Remove/impulse: unknown `id` at apply time is a silent no-op (idempotent)

**Per-tick cap:** `Simulation.maxEntityCommandsPerTick = 256` (excess dropped silently).

## Tick Integration Order

```
advance():
  1. Apply material commands (spell budget)
  2. Apply entity commands (spawn/remove/impulse) in enqueue order,
     then the queued material throws
  3. Material pass (chunk-row-band-major)
  4. Explosion pass (processPendingExplosions) — applies radial impulse to bodies
  5. Projectile pass
  6. Debris pass
  7. Rigid body pass (advanceRigidBodies)
     a. Gravity: velocity.y -= GravityFactor.default (256 Q8 = 1 cell/tick²)
     b. Sub-stepped swept AABB integration (max 16 cells/tick per axis)
     c. Collision resolution: clamp to flush contact, zero velocity into contact
     d. Mark occupied cells in MovedTracker
  8. tick = nextTick
  9. Publish snapshot (includes rigidBodies)
```

## Collision Model

**Blocking cells:** `Material.blocksCharacter == true` (solid, sand, ice, sanctuaryWall, crystal, pitch, gunpowder, gold) + world bounds.

**Swept AABB with sub-stepping:**
- Max per-tick displacement: 16 cells (4096 Q8) per axis
- Sub-steps: `steps = ceil(max(|vx|, |vy|) / 4096)`
- Per sub-step: candidate position = current + stepVelocity
- Query all cells in candidate AABB for blocking materials
- If collision: compute minimum translation vector (MTV) to push out along axis with smaller penetration (tie-break: x then y)
- Zero velocity component on collision axis, apply restitution: `velocity = -velocity * restitution / 256`
- Stop sub-stepping after first collision per tick

**Sand interaction (yielding blocker):**
- Sand blocks but can be displaced sideways (left/right/up/down) using deterministic `blastRoll` with salt `0x7269676964426f64` ("rigidBody")
- If displacement succeeds: sand moves, body continues
- If displacement fails: treated as solid blocker

**Negative coordinates:** All cell math uses floor division (`FixedPoint.cellFloor()` or equivalent) to correctly handle negative positions.

**World edge:** Cells outside `coordinateBounds` treated as blocking; body clamped at boundary.

## Impulse Sources

### Explosion Impulse (in `applyExplosion`, same tick)

For each body whose AABB intersects blast radius (Chebyshev distance from `input.center` ≤ `input.radius`):

```swift
let com = body.centerOfMass
let dx = com.x - FixedPoint.fromCells(x: center.x, y: center.y).x
let dy = com.y - FixedPoint.fromCells(x: center.x, y: center.y).y
let dist = max(abs(dx >> 8), abs(dy >> 8)) // cell distance
let magnitude = Int32(power * 256) / max(1, dist)
let impulse = FixedPoint(
    x: (dx * magnitude + dist/2) / dist,
    y: (dy * magnitude + dist/2) / dist
)
body.velocity &+= impulse
```

No RNG consumed; deterministic from `power`, `center`, body position.

### Character Contact Impulse (enqueued by `CaveRun` for next tick)

After `FixtureCharacter.advance`, `CaveRun` checks overlap between character AABB (7×16 cells) and body AABBs. For each overlap, enqueues `RigidBodyCommand.applyImpulse` for `tick+1` with impulse directed away from character center, fixed magnitude (256 Q8 = 1 cell/tick).

## RigidBodySnapshot

Presentation-only, read-only, value type. **Included in digest (authoritative state).**

```swift
public struct RigidBodySnapshot: Equatable, Sendable {
    public let id: UInt64
    public let width: UInt8
    public let height: UInt8
    public let position: FixedPoint
    public let velocity: FixedPoint
    public let angle: FixedPoint
    public let angularVelocity: FixedPoint
    public init(from entity: RigidBodyEntity)
    public var aabb: CellRect { ... } // for frustum culling
    public var centerOfMass: FixedPoint { ... }
}
```

## Snapshot & Digest

`SimulationSnapshot` includes `rigidBodies: [RigidBodySnapshot]` (sorted by id).

**Digest v16 layout** (appended after chunks):
```
bodyCount (UInt64)
for each body in id order:
    id (UInt64)
    width (UInt64)
    height (UInt64)
    position.x (Int64 sign-extended)
    position.y (Int64 sign-extended)
    velocity.x (Int64 sign-extended)
    velocity.y (Int64 sign-extended)
    angle (Int64 sign-extended)
    angularVelocity (Int64 sign-extended)
```

All words FNV-1a hashed in little-endian byte order.

## Save Format

**Rigid bodies are NOT saved** (transient session state, like projectiles, blastFlash, pendingExplosions). On load, in-flight bodies vanish; world geometry already reflects any carved terrain.

**Version bumps:**
- `SaveCodec.rulesVersion: 9 → 10` (rules change: new entity pass affects world state via collision/moved stamps)
- `SaveCodec.digestVersion: 15 → 16` (derives from `SimulationSnapshot.digestVersion`)
- Old saves (rulesVersion 9) throw `SaveError.unsupportedRulesVersion(9)` — no migration

## Non-Goals (This Slice)

- Rotation integration / torque
- Body-vs-body collision resolution
- Fluid/soft-body coupling
- Player riding on bodies
- Renderer/HUD/app changes
- Worldgen placement
- Input bindings
- Changes to material behaviors, explosion balance, character movement rules

## Determinism Rules

1. Bodies iterated in ascending `id` order (array kept sorted)
2. Zero `nextRandom()` calls in rigid body hot path
3. Sand displacement uses `blastRoll` (no RNG consumption)
4. Explosion impulse pure integer math
5. Character contact impulse enqueued for next tick, applied in id order
6. Sub-step count determined by velocity magnitude (deterministic)
7. Floor division for negative coordinates (`cellFloor`)