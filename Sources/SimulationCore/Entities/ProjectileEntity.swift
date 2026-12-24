import Foundation

/// A simulated projectile entity that advances in the fixed tick loop.
public struct ProjectileEntity: Sendable {
    public let id: UInt64
    public let blueprintId: String
    public var position: FixedPoint
    public var velocity: FixedPoint
    public let gravityFactor: GravityFactor
    public let maxSpeed: ProjectileSpeed
    public var lifetimeTicks: UInt16
    /// Flat damage bonus added to creature hits on impact.
    public let damageBonus: Int
    /// Who fired the projectile; decides body pass-through and player damage.
    public let owner: ProjectileOwner
    /// Projectile flags (bounce, friendlyFire, piercing, etc.) captured at spawn.
    /// Stored on the entity so modified blueprint flags persist through advance().
    public let flags: ProjectileBlueprint.Flags
    /// Maximum range in cells, captured at spawn from the blueprint; `nil` =
    /// no range. Stored on the entity so a modified blueprint's maxRange
    /// persists through advance().
    public let maxRange: Int?
    /// Cells traveled (Chebyshev distance) since spawn, for maxRange clamping.
    public private(set) var distanceTraveled: Int = 0
    public private(set) var age: UInt16 = 0
    public private(set) var hasImpacted: Bool = false
    /// Cells the projectile traversed during the most recent advance, including
    /// the origin cell and the terminal (impact or destination) cell.
    /// Session-only data for creature hit detection; not part of any snapshot.
    public private(set) var lastPath: [CellPosition] = []
    /// When the payload is released, captured at spawn; `nil` = no payload.
    /// Session-only, like the payload fields below: not part of any snapshot.
    public let payloadTrigger: PayloadTrigger?
    /// Registry id of the payload spell, captured at spawn.
    public let payloadBlueprintId: String?
    /// Stat modifiers of the first payload, captured at spawn.
    public let payloadModifiers: [StatModifier]
    /// Links after the first hop, captured at spawn; the released payload takes
    /// the first as its own trigger and payload.
    public let nestedPayloads: [PayloadLink]
    /// Payload hops this projectile may still release: a spawned carrier starts
    /// at `ProjectileBlueprint.maxPayloadDepth`, each released payload one lower,
    /// and a projectile at 0 never releases.
    public let payloadDepth: UInt8
    /// True once the payload was released; a carrier releases at most once.
    public private(set) var payloadFired = false
    /// Cell the projectile bounced off during the most recent advance, or nil.
    private(set) var lastBounceCell: CellPosition?

    public init(id: UInt64,
                blueprintId: String,
                position: FixedPoint,
                velocity: FixedPoint,
                gravityFactor: GravityFactor,
                maxSpeed: ProjectileSpeed,
                lifetimeTicks: UInt16,
                damageBonus: Int = 0,
                owner: ProjectileOwner = .world,
                flags: ProjectileBlueprint.Flags = [],
                maxRange: Int? = nil,
                payloadTrigger: PayloadTrigger? = nil,
                payloadBlueprintId: String? = nil,
                payloadModifiers: [StatModifier] = [],
                nestedPayloads: [PayloadLink] = [],
                payloadDepth: UInt8 = ProjectileBlueprint.maxPayloadDepth) {
        self.id = id
        self.blueprintId = blueprintId
        self.position = position
        self.velocity = velocity
        self.gravityFactor = gravityFactor
        self.maxSpeed = maxSpeed
        self.lifetimeTicks = lifetimeTicks
        self.damageBonus = damageBonus
        self.owner = owner
        self.flags = flags
        self.maxRange = maxRange
        self.payloadTrigger = payloadTrigger
        self.payloadBlueprintId = payloadBlueprintId
        self.payloadModifiers = payloadModifiers
        self.nestedPayloads = nestedPayloads
        self.payloadDepth = payloadDepth
        self.distanceTraveled = 0
    }

    /// Consumes the payload release for the advance that just ran and returns
    /// the cell the payload spawns at, or nil when nothing is released this
    /// tick. `impactCell` is what that advance returned.
    ///   - `.onImpact`: the impact cell, or the cell bounced off (a bounce
    ///     counts as an impact).
    ///   - `.afterTicks(n)`: the current cell once `age` reaches `n` while the
    ///     carrier is still in flight; a carrier that ends first releases nothing.
    ///   - `.onDeath`: where the carrier ends: the impact cell, or the current
    ///     cell on lifetime or range expiry.
    /// A carrier without a trigger or payload id, one at depth 0, or one that
    /// already released, returns nil. Any release marks `payloadFired`, even if
    /// the caller then cannot spawn the payload.
    mutating func takePayloadRelease(impactCell: CellPosition?) -> CellPosition? {
        guard let payloadTrigger, payloadBlueprintId != nil, payloadDepth > 0, !payloadFired else { return nil }
        let alive = impactCell == nil && !hasImpacted && lifetimeTicks > 0
        let release: CellPosition?
        switch payloadTrigger {
        case .onImpact:
            release = impactCell ?? lastBounceCell
        case .afterTicks(let ticks):
            release = alive && age >= ticks ? position.cell() : nil
        case .onDeath:
            release = alive ? nil : (impactCell ?? position.cell())
        }
        if release != nil {
            payloadFired = true
        }
        return release
    }

    /// Advances the projectile by one simulation tick.
    /// Returns the impact cell if the projectile collided with a blocking material,
    /// a non-empty material (when not piercing), or the world edge,
    /// or nil if it is still moving, bounced, or has expired (lifetime/range reached 0).
    mutating func advance(canVisit: (CellPosition) -> Bool,
                          materialAt: (CellPosition) -> Material,
                          blueprint: ProjectileBlueprint,
                          isFriendlyCell: (CellPosition) -> Bool) -> CellPosition? {
        guard !hasImpacted, lifetimeTicks > 0 else { return nil }
        lastBounceCell = nil

        // Range clamp: expire when distance traveled reaches maxRange.
        // Uses the entity's spawn-captured maxRange (not the registry blueprint)
        // so modified blueprints passed to spawnProjectile are honored.
        // Treated as fuse expiry (lifetime → 0, hasImpacted stays false) so an
        // explosive projectile still detonates at the end of its range rather
        // than vanishing, matching lifetime expiry semantics.
        if let maxRange, distanceTraveled >= maxRange {
            lifetimeTicks = 0
            return nil
        }

        let fromCell = position.cell()
        lifetimeTicks -= 1
        age += 1

        // Compute new position: position += velocity (velocity components are
        // bounded by speed by construction: distance = max(|dx|, |dy|)).
        let newPosition = FixedPoint(
            x: position.x &+ velocity.x,
            y: position.y &+ velocity.y
        )

        // Apply gravity AFTER movement (y increases upward in world coords);
        // affects the next tick's velocity.
        if gravityFactor > 0 {
            velocity.y = velocity.y &- Int32(gravityFactor)
        }

        // Bresenham line from fromCell to newPosition.cell() for collision
        let toCell = newPosition.cell()

        // If position didn't change cell, just update position and continue
        if fromCell == toCell {
            position = newPosition
            lastPath = [fromCell]
            return nil
        }

        // Clear path for this tick
        lastPath.removeAll(keepingCapacity: true)
        lastPath.append(fromCell)

        // Check each cell along the Bresenham segment for collision.
        // The bounce logic requires knowing the actual Bresenham step that
        // entered the blocking cell, so bresenhamCollision returns the previous
        // cell (pre-hit cell) along with the hit cell.
        let isPiercing = self.flags.contains(.piercing)
        let hasBounce = self.flags.contains(.bounce)
        let canHitFriendly = self.flags.contains(.friendlyFire)

        if let collision = bresenhamCollision(
            from: fromCell,
            to: toCell,
            canVisit: canVisit,
            materialAt: materialAt,
            isPiercing: isPiercing,
            isFriendlyCell: isFriendlyCell,
            canHitFriendly: canHitFriendly,
            path: &lastPath
        ) {
            let hitCell = collision.cell
            let material = collision.material
            let prevCell = collision.prevCell

            // Track distance traveled for this tick (Chebyshev step into hit cell)
            distanceTraveled += max(abs(hitCell.x - prevCell.x), abs(hitCell.y - prevCell.y))

            // Bounce logic: reflect off solid (blocksCharacter) cells when flag is set.
            // Terminate the tick here — reflected motion resumes next tick.
            if material.blocksCharacter && hasBounce {
                // Clamp position to impact cell center (Q8)
                position = FixedPoint.fromCells(x: hitCell.x, y: hitCell.y)

                // Reflect velocity based on actual Bresenham step (sx, sy) into the hit cell.
                // The step direction tells us which axis we hit:
                //   dx != 0, dy != 0 → corner → flip both
                //   dx != 0        → vertical wall (approached horizontally) → flip x
                //   dy != 0        → horizontal wall/floor/ceiling → flip y
                let stepDX = hitCell.x - prevCell.x
                let stepDY = hitCell.y - prevCell.y
                if stepDX != 0 && stepDY != 0 {
                    velocity.x = 0 &- velocity.x
                    velocity.y = 0 &- velocity.y
                } else if stepDX != 0 {
                    velocity.x = 0 &- velocity.x
                } else if stepDY != 0 {
                    velocity.y = 0 &- velocity.y
                }
                lastBounceCell = hitCell

                // Bounce continues: do NOT set hasImpacted, do NOT return impact cell.
                // Return nil so the caller keeps the projectile active.
                return nil
            }

            // Non-bounce impact (blocksCharacter without bounce,
            // non-piercing at non-empty material, or world edge).
            position = FixedPoint.fromCells(x: hitCell.x, y: hitCell.y)
            hasImpacted = true
            return hitCell
        } else {
            // No collision: track full step distance and update position
            let stepDist = max(abs(toCell.x - fromCell.x), abs(toCell.y - fromCell.y))
            distanceTraveled += stepDist
            position = newPosition
            return nil
        }
    }

    /// Bresenham line algorithm with collision detection.
    /// Returns the first collision cell with material, the previous cell,
    /// and approach direction, or nil if the path reaches the target cleanly.
    ///
    /// Collision rules:
    ///   - World edge (canVisit false): terminal impact.
    ///   - blocksCharacter material:
    ///       * if friendly cell && !canHitFriendly → pass through (friendly fire off)
    ///       * otherwise → impact
    ///   - Non-piercing + non-empty material:
    ///       * if friendly cell && !canHitFriendly → pass through (friendly fire off)
    ///       * otherwise → impact
    ///   - Piercing + non-empty material → pass through (default behavior)
    private func bresenhamCollision(
        from: CellPosition,
        to: CellPosition,
        canVisit: (CellPosition) -> Bool,
        materialAt: (CellPosition) -> Material,
        isPiercing: Bool,
        isFriendlyCell: (CellPosition) -> Bool,
        canHitFriendly: Bool,
        path: inout [CellPosition]
    ) -> (cell: CellPosition, material: Material, prevCell: CellPosition)? {
        var x = from.x
        var y = from.y
        let dx = abs(to.x - from.x)
        let dy = abs(to.y - from.y)
        let sx = from.x < to.x ? 1 : -1
        let sy = from.y < to.y ? 1 : -1
        var err = dx - dy
        /// Bresenham step cap: `max(dx, dy)` is the theoretical maximum, plus a
        /// small guard for pathological rounding. Beyond this, the tick must stop.
        let stepCap = max(dx, dy) + 4
        var steps = 0
        var prevCell = from

        while true {
            let cell = CellPosition(x: x, y: y)
            path.append(cell)

            steps += 1
            guard steps <= stepCap else { return nil }

            // Skip the starting cell (already occupied by projectile origin)
            if cell != from {
                // Check world bounds
                if !canVisit(cell) {
                    return (cell, .empty, prevCell) // hit world edge
                }

                let material = materialAt(cell)

                // Friendly fire check: if cell is in owner body AND projectile
                // CAN hit friendly, treat as impact regardless of material.
                // This covers cells occupied by the owner's body even when
                // the material at that cell is empty.
                if isFriendlyCell(cell) {
                    if canHitFriendly {
                        return (cell, material, prevCell)
                    }
                    // Friendly fire off: pass through owner body cell
                } else if material.blocksCharacter {
                    return (cell, material, prevCell)
                } else if !isPiercing && material != .empty {
                    return (cell, material, prevCell)
                }
            }

            prevCell = cell

            if x == to.x && y == to.y { break }

            let e2 = 2 * err
            if e2 > -dy {
                err -= dy
                x += sx
            }
            if e2 < dx {
                err += dx
                y += sy
            }
        }

        return nil
    }

    /// Creates a snapshot for rendering/presentation.
    func snapshot() -> ProjectileSnapshot {
        ProjectileSnapshot(from: self)
    }

    /// Advances a digging projectile one tick along its Bresenham flight path.
    /// Removes soft materials (sand, ice, slime, gunpowder) as it passes, passes
    /// through empty and non-diggable materials, and stops at the first `.solid`
    /// cell or world edge without leaving a footprint.
    ///
    /// - Parameters:
    ///   - canVisit: Bounds check closure (`isInBounds` for digging; world edge = stop).
    ///   - materialAt: Material lookup closure.
    ///   - blueprint: The projectile's blueprint (must have `.digging` flag).
    ///   - moved: Output set receiving dug cells so the tick pass can union them.
    /// - Returns: `(impactCell, dugCells)` where `impactCell` is non-nil when the
    ///   projectile stopped (rock or edge) and should be removed; `dugCells` are
    ///   cells emptied by digging this tick.
    mutating func advanceDigging(
        canVisit: (CellPosition) -> Bool,
        materialAt: (CellPosition) -> Material,
        blueprint: ProjectileBlueprint,
        moved: inout MovedTracker
    ) -> (impactCell: CellPosition?, dugCells: [CellPosition]) {
        guard !hasImpacted, lifetimeTicks > 0 else { return (nil, []) }

        let fromCell = position.cell()
        lifetimeTicks -= 1
        age += 1

        // Compute new position: position += velocity
        let newPosition = FixedPoint(
            x: position.x &+ velocity.x,
            y: position.y &+ velocity.y
        )

        // Apply gravity AFTER movement; affects the next tick's velocity.
        if blueprint.gravityFactor > 0 {
            velocity.y = velocity.y &- Int32(blueprint.gravityFactor)
        }

        let toCell = newPosition.cell()
        if fromCell == toCell {
            position = newPosition
            return (nil, [])
        }

        // Bresenham iteration from fromCell (exclusive) to toCell (inclusive)
        var x = fromCell.x
        var y = fromCell.y
        let dx = abs(toCell.x - fromCell.x)
        let dy = abs(toCell.y - fromCell.y)
        let sx = fromCell.x < toCell.x ? 1 : -1
        let sy = fromCell.y < toCell.y ? 1 : -1
        var err = dx - dy
        /// Bresenham step cap: `max(dx, dy)` is the theoretical maximum, plus a
        /// small guard for pathological rounding. Beyond this, the tick must stop.
        let stepCap = max(dx, dy) + 4
        var steps = 0

        var dugCells: [CellPosition] = []
        let diggable: Set<Material> = [.sand, .ice, .slime, .gunpowder]

        while true {
            let cell = CellPosition(x: x, y: y)

            steps += 1
            guard steps <= stepCap else {
                // Step cap exceeded: deposit at current cell and stop.
                moved.formUnion(dugCells)
                return (nil, dugCells)
            }

            if cell != fromCell {
                if !canVisit(cell) {
                    // World edge: stop at edge cell, remove projectile, no footprint.
                    position = FixedPoint.fromCells(x: cell.x, y: cell.y)
                    hasImpacted = true
                    moved.formUnion(dugCells)
                    return (cell, dugCells)
                }

                let material = materialAt(cell)

                // Indestructible guard: sanctuary walls stop digging like solid rock.
                if material.isIndestructible {
                    position = FixedPoint.fromCells(x: cell.x, y: cell.y)
                    hasImpacted = true
                    moved.formUnion(dugCells)
                    return (cell, dugCells)
                }

                if diggable.contains(material) {
                    dugCells.append(cell)
                } else if material == .solid {
                    // Rock: stop at rock cell, rock unchanged, no footprint.
                    position = FixedPoint.fromCells(x: cell.x, y: cell.y)
                    hasImpacted = true
                    moved.formUnion(dugCells)
                    return (cell, dugCells)
                }
                // else: pass through empty, water, fire, lava, etc.
            }

            if x == toCell.x && y == toCell.y { break }

            let e2 = 2 * err
            if e2 > -dy { err -= dy; x += sx }
            if e2 < dx  { err += dx; y += sy }
        }

        position = newPosition
        moved.formUnion(dugCells)
        return (nil, dugCells)
    }
}