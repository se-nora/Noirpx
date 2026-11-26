import Foundation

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
    public internal(set) var age: UInt16 = 0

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
    ) {
        self.id = id
        self.width = width
        self.height = height
        self.position = position
        self.velocity = velocity
        self.angle = angle
        self.angularVelocity = angularVelocity
        self.mass = mass
        self.restitution = restitution
        self.lifetimeTicks = lifetimeTicks
        self.age = 0
    }

    /// Returns the AABB in world cell coordinates at the given position.
    public func aabb(at pos: FixedPoint) -> CellRect {
        let minX = Int(pos.x >> 8)
        let minY = Int(pos.y >> 8)
        let maxX = minX + Int(width) - 1
        let maxY = minY + Int(height) - 1
        return CellRect(minX: minX, minY: minY, maxX: maxX, maxY: maxY)
    }

    /// Returns the current AABB in world cell coordinates.
    public var currentAABB: CellRect {
        aabb(at: position)
    }

    /// Returns the center of mass in Q8 world coordinates.
    public var centerOfMass: FixedPoint {
        let halfW = FixedPoint(x: Int32(width) << 7, y: 0)
        let halfH = FixedPoint(x: 0, y: Int32(height) << 7)
        return position &+ halfW &+ halfH
    }

    /// Advances the rigid body by one tick, handling collision with the material grid.
    /// Returns the new position and velocity after collision resolution.
    /// - Parameters:
    ///   - materialAt: Closure to query material at a cell position.
    ///   - gravityFactor: Gravity acceleration in Q8 (default 256 = 1 cell/tick²).
    ///   - blastRoll: Deterministic roll function for sand displacement (position, tick, salt -> UInt64).
    ///   - tick: Current simulation tick.
    /// - Returns: Tuple of (newPosition, newVelocity, didCollide, flashCells)
    public mutating func advance(
        materialAt: (CellPosition) -> Material,
        gravityFactor: UInt16 = 256,
        blastRoll: (CellPosition, UInt64, UInt64) -> UInt64,
        tick: UInt64
    ) -> (position: FixedPoint, velocity: FixedPoint, didCollide: Bool, flashCells: [CellPosition]) {
        var pos = position
        var vel = velocity
        var didCollide = false
        var flashCells: [CellPosition] = []

        // Apply gravity
        if gravityFactor > 0 {
            vel.y = vel.y &- Int32(gravityFactor)
        }

        // If no velocity, just update position and return
        if vel.x == 0 && vel.y == 0 {
            position = pos
            velocity = vel
            age &+= 1
            return (pos, vel, false, [])
        }

        // Conservative advancement: sub-step to prevent tunneling
        // Max per-sub-step displacement in cells (Q8). Cap = 1 cell = 256 Q8.
        let maxDisplacement: Int32 = 256
        let dx = abs(vel.x)
        let dy = abs(vel.y)
        let maxStep = max(dx, dy)
        let steps = max(1, (maxStep + maxDisplacement - 1) / maxDisplacement)

        let stepV = FixedPoint(x: vel.x / Int32(steps), y: vel.y / Int32(steps))

        for _ in 0..<steps {
            let candidatePos = pos &+ stepV
            let candidateAABB = aabb(at: candidatePos)

            // Query blocking cells in candidate AABB
            var blockingCells: [(CellPosition, Material)] = []
            for x in candidateAABB.minX...candidateAABB.maxX {
                for y in candidateAABB.minY...candidateAABB.maxY {
                    let cellPos = CellPosition(x: x, y: y)
                    let mat = materialAt(cellPos)
                    if mat.blocksCharacter {
                        blockingCells.append((cellPos, mat))
                    }
                }
            }

            if blockingCells.isEmpty {
                pos = candidatePos
                continue
            }

            // Collision detected - resolve by minimum translation vector
            // Prefer the axis of primary movement to correctly resolve floor/ceiling vs wall collisions
            let preferY = abs(stepV.y) > abs(stepV.x)
            var bestMTV: (axis: Axis, amount: Int) = (preferY ? .y : .x, Int.max)

            for (cellPos, material) in blockingCells {
                let cellRect = CellRect(minX: cellPos.x, minY: cellPos.y, maxX: cellPos.x, maxY: cellPos.y)
                let penetrationX = candidateAABB.penetrationX(with: cellRect)
                let penetrationY = candidateAABB.penetrationY(with: cellRect)

                if preferY {
                    // Prefer Y axis: check Y first, then X
                    if penetrationY > 0 && penetrationY <= bestMTV.amount {
                        bestMTV = (.y, penetrationY)
                    }
                    if penetrationX > 0 && penetrationX < bestMTV.amount {
                        bestMTV = (.x, penetrationX)
                    }
                } else {
                    // Prefer X axis: check X first, then Y
                    if penetrationX > 0 && penetrationX <= bestMTV.amount {
                        bestMTV = (.x, penetrationX)
                    }
                    if penetrationY > 0 && penetrationY < bestMTV.amount {
                        bestMTV = (.y, penetrationY)
                    }
                }
            }

            // Push out from candidatePos along minimum penetration axis (tie-break: x then y)
            // This places the body flush against the blocking cell
            // Position is the min coordinate of the AABB
            switch bestMTV.axis {
            case .x:
                if stepV.x > 0 {
                    // Moving right, hit left side of block -> position at block.x - width
                    pos.x = (Int32(candidateAABB.minX) - Int32(bestMTV.amount)) << 8
                } else {
                    // Moving left, hit right side of block -> position at block.x + 1
                    pos.x = (Int32(candidateAABB.minX) + Int32(bestMTV.amount)) << 8
                }
                // Apply restitution
                let rest = Int32(restitution)
                vel.x = -((vel.x * rest) >> 8)
            case .y:
                if stepV.y > 0 {
                    // Moving up, hit bottom of block -> position at block.maxY + 1 - height
                    pos.y = (Int32(candidateAABB.minY) - Int32(bestMTV.amount)) << 8
                } else {
                    // Moving down, hit top of block -> position at block.minY + 1
                    pos.y = (Int32(candidateAABB.minY) + Int32(bestMTV.amount)) << 8
                }
                let rest = Int32(restitution)
                vel.y = -((vel.y * rest) >> 8)
            }

            didCollide = true

            // After collision, check for sand displacement
            // Sand yields if there's space to displace to sides
            for (cellPos, material) in blockingCells where material == .sand {
                let displaced = tryDisplaceSand(
                    at: cellPos,
                    bodyAABB: candidateAABB,
                    velocity: stepV,
                    materialAt: materialAt,
                    blastRoll: blastRoll,
                    tick: tick
                )
                if displaced {
                    // Sand moved, body can continue (but we already pushed out)
                    // Continue to next sub-step without zeroing velocity further
                    continue
                }
                // Sand couldn't displace - treated as solid (already handled by MTV)
            }

            // Stop sub-stepping after first collision this tick
            break
        }

        position = pos
        velocity = vel
        age &+= 1
        return (pos, vel, didCollide, flashCells)
    }

    /// Attempts to displace sand at the given position using blastRoll for deterministic direction.
    /// Returns true if sand was successfully displaced.
    private func tryDisplaceSand(
        at cellPos: CellPosition,
        bodyAABB: CellRect,
        velocity: FixedPoint,
        materialAt: (CellPosition) -> Material,
        blastRoll: (CellPosition, UInt64, UInt64) -> UInt64,
        tick: UInt64
    ) -> Bool {
        // Determine displacement direction using blastRoll (no RNG consumption)
        // Salt: "rigidBody" in hex = 0x7269676964426f64
        let roll = blastRoll(cellPos, tick, 0x7269676964426f64)
        let direction = Int(roll % 4) // 0=left, 1=right, 2=up, 3=down

        let directions: [(dx: Int, dy: Int)] = [(-1, 0), (1, 0), (0, -1), (0, 1)]
        let (dx, dy) = directions[direction]

        let targetPos = CellPosition(x: cellPos.x + dx, y: cellPos.y + dy)

        // Check if target is empty and within bounds
        if materialAt(targetPos) == .empty {
            // In a real implementation, we'd need to mutate the grid
            // For now, return false since we can't mutate from here
            // The actual sand displacement will be handled by the simulation
            return false
        }
        return false
    }

    public mutating func applyImpulse(_ impulse: FixedPoint, at worldPoint: FixedPoint? = nil) {
        // Impulse applied to center of mass for now (no torque this slice)
        velocity = velocity &+ impulse
    }

    public mutating func decrementLifetime() -> Bool {
        if lifetimeTicks > 0 {
            if age >= lifetimeTicks {
                return true // Should despawn
            }
        }
        return false
    }
}

private extension RigidBodyEntity {
    enum Axis {
        case x, y
    }
}