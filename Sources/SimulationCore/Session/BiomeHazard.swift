import Foundation

/// A biome-level hazard that falls from the ceiling and damages anything it lands on.
///
/// Currently only `fallingIce` is implemented (Frozen Vault biome). Hazards are
/// session-scoped: spawned during `CaveRun.init`, never persisted, never part of
/// `SimulationSnapshot.digest`.
public struct BiomeHazard: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable, CaseIterable {
        case fallingIce
    }

    public let id: UInt64
    public let kind: Kind
    /// World-cell top-left of the hazard body.
    public var position: CellPosition
    /// Body width/height in cells.
    public let size: CellPosition
    /// Vertical fall speed in cells per tick (positive = downward).
    public let fallSpeed: Int
    /// Whether the hazard has landed (hit floor) and become inert.
    public var landed: Bool = false
    /// Ticks since last movement step (for sub-tick fall speed).
    public var stepAccumulator: Int = 0

    /// Damage dealt to player/creature on impact.
    public let damage: Int

    public init(
        id: UInt64,
        kind: Kind,
        position: CellPosition,
        size: CellPosition,
        fallSpeed: Int,
        damage: Int
    ) {
        self.id = id
        self.kind = kind
        self.position = position
        self.size = size
        self.fallSpeed = fallSpeed
        self.damage = damage
    }

    /// Body cells occupied by this hazard.
    public var bodyCells: Set<CellPosition> {
        var cells: Set<CellPosition> = []
        for dy in 0..<size.y {
            for dx in 0..<size.x {
                cells.insert(CellPosition(x: position.x + dx, y: position.y + dy))
            }
        }
        return cells
    }

    /// Returns the cell directly below the hazard body (for floor detection).
    public var floorCell: CellPosition {
        CellPosition(x: position.x + size.x / 2, y: position.y - 1)
    }
}

/// Result of advancing biome hazards one tick.
public struct BiomeHazardTickResult: Sendable {
    /// Hazards that landed this tick and should be removed.
    public var landedRemovalIDs: [UInt64] = []
    /// Player damage events: (hazardID, damageAmount).
    public var playerDamage: [(hazardID: UInt64, damage: Int)] = []
}

/// Advances all biome hazards one tick against the material grid and character body.
///
/// - Parameters:
///   - hazards: In-out array of hazards (mutated in place: positions, landed flag).
///   - materialAt: Lookup for the final stamped world material at a grid cell.
///   - characterBody: Set of character body cells for collision detection.
///   - worldBounds: World Y coordinate bounds for clamping.
/// - Returns: Tick result with landed IDs and player damage events.
public func advanceBiomeHazards(
    hazards: inout [BiomeHazard],
    materialAt: (CellPosition) -> Material,
    characterBody: Set<CellPosition>,
    worldBounds: ClosedRange<Int>
) -> BiomeHazardTickResult {
    var result = BiomeHazardTickResult()

    for index in hazards.indices where !hazards[index].landed {
        let h = hazards[index]

        // Step down by fallSpeed cells per tick.
        let newY = h.position.y - h.fallSpeed

        // Move to new position first.
        hazards[index].position = CellPosition(x: h.position.x, y: newY)

        // Collision with character body: deal damage and mark landed.
        let body = hazards[index].bodyCells
        if !body.isDisjoint(with: characterBody) {
            hazards[index].landed = true
            result.landedRemovalIDs.append(h.id)
            result.playerDamage.append((hazardID: h.id, damage: h.damage))
            continue
        }

        // Check floor beneath the new position.
        let floorPos = CellPosition(x: h.position.x + h.size.x / 2, y: newY - 1)
        let floorBelowNew = materialAt(floorPos)
        let hitFloor = floorBelowNew != .empty && floorBelowNew.blocksCharacter

        if hitFloor || newY <= worldBounds.lowerBound {
            hazards[index].landed = true
            result.landedRemovalIDs.append(h.id)
            continue
        }
    }

    return result
}
