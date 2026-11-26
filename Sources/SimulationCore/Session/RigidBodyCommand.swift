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
        let charCenterX = FixedPoint.fromCells(x: rectMin.x + width / 2, y: 0).x
        let charCenterY = FixedPoint.fromCells(x: 0, y: rectMin.y + height / 2).y

        for body in rigidBodies {
            let bodyMinX = body.position.x >> 8
            let bodyMaxX = (body.position.x + Int32(body.width) * 256 - 1) >> 8
            let bodyMinY = body.position.y >> 8
            let bodyMaxY = (body.position.y + Int32(body.height) * 256 - 1) >> 8

            // Check AABB overlap
            if bodyMaxX < rectMin.x || bodyMinX > rectMin.x + width - 1 ||
               bodyMaxY < rectMin.y || bodyMinY > rectMin.y + height - 1 {
                continue
            }

            // Compute impulse direction away from character center
            let bodyComX = body.position.x + (Int32(body.width) << 7)
            let bodyComY = body.position.y + (Int32(body.height) << 7)
            let dx = bodyComX - charCenterX
            let dy = bodyComY - charCenterY
            let dist = max(abs(dx), abs(dy))
            if dist == 0 { continue }

            let ix = (dx * impulseMagnitude.x + dist / 2) / dist
            let iy = (dy * impulseMagnitude.y + dist / 2) / dist
            let impulse = FixedPoint(x: ix, y: iy)

            try enqueueEntityCommand(.applyImpulse(id: body.id, impulse: impulse, worldPoint: body.centerOfMass), forTick: nextTick)
        }
    }
}