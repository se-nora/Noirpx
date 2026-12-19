import Foundation

/// Commands for rigid body lifecycle and impulse application.
/// Enqueued via `Simulation.enqueueEntityCommand(_:forTick:)` and applied in tick order.
public enum RigidBodyCommand: Equatable, Sendable {
    /// Spawn a new rigid body.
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
    
    /// Remove a rigid body by ID.
    case remove(id: UInt64)
    
    /// Apply an impulse to a rigid body at a world point.
    /// The impulse is applied at the next tick's command phase.
    case applyImpulse(id: UInt64, impulse: FixedPoint, worldPoint: FixedPoint)
}

extension Simulation {
    /// Maximum number of rigid body commands per tick (prevents queue flooding).
    public static let maxEntityCommandsPerTick = 256
    
    /// Enqueues a rigid body command for a future tick.
    /// - Parameters:
    ///   - command: The command to enqueue.
    ///   - tick: The tick at which to apply the command (must be > current tick).
    /// - Throws: `SimulationError.commandTickNotInFuture` if tick <= current tick.
    ///           `SimulationError.positionOutOfBounds` if spawn position is outside world bounds.
    public mutating func enqueueEntityCommand(_ command: RigidBodyCommand, forTick tick: UInt64) throws {
        guard tick > self.currentTick else {
            throw SimulationError.commandTickNotInFuture
        }
        
        // Validate spawn position bounds
        if case .spawn(_, let width, let height, let position, _, _, _, _, _) = command {
            let minX = Int(position.x >> 8)
            let minY = Int(position.y >> 8)
            let maxX = minX + Int(width) - 1
            let maxY = minY + Int(height) - 1
            
            let bounds = Simulation.coordinateBounds
            if minX < bounds.lowerBound || maxX > bounds.upperBound || minY < bounds.lowerBound || maxY > bounds.upperBound {
                throw SimulationError.positionOutOfBounds(CellPosition(x: minX, y: minY))
            }
        }
        
        var commands = entityCommands[tick] ?? []
        guard commands.count < Simulation.maxEntityCommandsPerTick else {
            // Silently drop excess commands (same behavior as material command budget)
            return
        }
        commands.append(command)
        entityCommands[tick] = commands
    }

    /// Enqueues character contact impulses for all rigid bodies overlapping the given AABB.
    /// Called by CaveRun after character.advance(). Impulses apply at next tick (tick+1).
    /// - Parameters:
    ///   - rectMin: Min corner of character AABB in cell coordinates.
    ///   - width: Character width in cells.
    ///   - height: Character height in cells.
    ///   - nextTick: The tick at which impulses should apply (typically current tick + 1).
    ///   - impulse: Impulse vector to apply (Q8). Direction is computed per-body away from character center.
    public mutating func enqueueCharacterContactImpulse(
        rectMin: CellPosition,
        width: Int,
        height: Int,
        nextTick: UInt64,
        impulseMagnitude: FixedPoint = FixedPoint(x: 256, y: 512)
    ) throws {
        let charCenter = Self.characterCenterQ8(rectMin: rectMin, width: width, height: height)

        for body in rigidBodies {
            guard Self.rigidBody(body, overlaps: rectMin, width: width, height: height) else { continue }

            // Compute impulse direction away from character center
            let bodyComX = body.position.x + (Int32(body.width) << 7)
            let bodyComY = body.position.y + (Int32(body.height) << 7)
            let dx = bodyComX - charCenter.x
            let dy = bodyComY - charCenter.y
            let dist = max(abs(dx), abs(dy))
            if dist == 0 { continue }

            let impulse = FixedPoint(
                x: Self.awayComponent(dx, magnitude: impulseMagnitude.x, distance: dist),
                y: Self.awayComponent(dy, magnitude: impulseMagnitude.y, distance: dist)
            )

            try enqueueEntityCommand(.applyImpulse(id: body.id, impulse: impulse, worldPoint: body.centerOfMass), forTick: nextTick)
        }
    }

    /// Enqueues a forward kick impulse for every rigid body overlapping the rectangle directly in
    /// front of the character (one character width/height, adjacent to the facing side), in body id order.
    /// - Parameters:
    ///   - characterMin: Min corner of the character AABB in cell coordinates.
    ///   - width: Character width in cells.
    ///   - height: Character height in cells.
    ///   - direction: Facing, `1` (right) or `-1` (left).
    ///   - grounded: A grounded kick is purely horizontal; an airborne kick also pushes away from the character center vertically.
    ///   - magnitude: Impulse magnitude in Q8 along the kick axis.
    ///   - nextTick: The tick at which impulses should apply (must be > current tick).
    mutating func enqueueCharacterKickImpulse(
        characterMin: CellPosition,
        width: Int,
        height: Int,
        direction: Int32,
        grounded: Bool,
        magnitude: Int32,
        nextTick: UInt64
    ) throws {
        let kickMin = CellPosition(
            x: direction > 0 ? characterMin.x + width : characterMin.x - width,
            y: characterMin.y
        )
        let charCenter = Self.characterCenterQ8(rectMin: characterMin, width: width, height: height)

        for body in rigidBodies {
            guard Self.rigidBody(body, overlaps: kickMin, width: width, height: height) else { continue }

            var verticalImpulse: Int32 = 0
            if !grounded {
                let dx = body.position.x + (Int32(body.width) << 7) - charCenter.x
                let dy = body.position.y + (Int32(body.height) << 7) - charCenter.y
                let dist = max(abs(dx), abs(dy))
                // |dy| <= dist, so the result stays within +/-magnitude without a clamp.
                if dist > 0 {
                    verticalImpulse = Self.awayComponent(dy, magnitude: magnitude, distance: dist)
                }
            }

            try enqueueEntityCommand(
                .applyImpulse(
                    id: body.id,
                    impulse: FixedPoint(x: direction * magnitude, y: verticalImpulse),
                    worldPoint: body.centerOfMass
                ),
                forTick: nextTick
            )
        }
    }

    /// Whether the body's cell box overlaps the rectangle (inclusive edges).
    private static func rigidBody(_ body: RigidBodyEntity, overlaps rectMin: CellPosition, width: Int, height: Int) -> Bool {
        let bodyMinX = body.position.x >> 8
        let bodyMaxX = (body.position.x + Int32(body.width) * 256 - 1) >> 8
        let bodyMinY = body.position.y >> 8
        let bodyMaxY = (body.position.y + Int32(body.height) * 256 - 1) >> 8
        return !(bodyMaxX < rectMin.x || bodyMinX > rectMin.x + width - 1 ||
                 bodyMaxY < rectMin.y || bodyMinY > rectMin.y + height - 1)
    }

    /// Character AABB center in Q8, rounded down to a whole cell.
    private static func characterCenterQ8(rectMin: CellPosition, width: Int, height: Int) -> FixedPoint {
        FixedPoint.fromCells(x: rectMin.x + width / 2, y: rectMin.y + height / 2)
    }

    /// `delta * magnitude / distance` with `distance / 2` added before the truncating division.
    private static func awayComponent(_ delta: Int32, magnitude: Int32, distance: Int32) -> Int32 {
        (delta * magnitude + distance / 2) / distance
    }
}