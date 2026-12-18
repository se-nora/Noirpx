import Foundation

/// Frozen soil — falls like a powder, melts at neighbor heat > 30, carries heat when moving.
final class PermafrostBehavior: MovingBehavior, @unchecked Sendable {
    /// Heat threshold above which permafrost melts to water: the permafrost row's meltPoint.
    static var meltThreshold: UInt16 {
        guard let point = Material.permafrost.properties.meltPoint else {
            preconditionFailure("permafrost row declares no meltPoint")
        }
        return point
    }

    override var acts: Bool { true }
    override var usesDirection: Bool { true }
    override func offsets(direction: Int) -> [(Int, Int)] {
        [(0, -1), (direction, -1), (-direction, -1)]
    }
    override func canDisplace(_ material: Material, dy: Int) -> Bool {
        material == .water || material == .oil
    }

    override func resolve(source: CellPosition, current: Material, destinations: [CellPosition],
                          direction: Int, maximumY: Int, canVisit: (CellPosition) -> Bool,
                          material: (CellPosition) -> Material,
                          moved: MovedTracker,
                          secondary: [CellPosition],
                          thermal: (CellPosition) -> ThermalCellState,
                          rng: () -> Bool = { false }) -> MaterialAction {
        // Check 8-connected neighbors for heat > meltThreshold
        let neighbors8 = [(-1,-1),(0,-1),(1,-1),(-1,0),(1,0),(-1,1),(0,1),(1,1)]
        let hasHeatSource = neighbors8.contains { dx, dy in
            let t = CellPosition(x: source.x + dx, y: source.y + dy)
            guard canVisit(t) else { return false }
            let m = material(t)
            if m == .fire || m == .lava { return true }
            return thermal(t).heat > Self.meltThreshold
        }
        if hasHeatSource {
            // Melts to water
            var action = MaterialAction()
            action.writes.append((source, .water))
            action.moved.append(source)
            action.thermalWrites.append((source, .zero))
            return action
        }
        // Otherwise falls like a powder — carry thermal state like IceBehavior
        var action = super.resolve(source: source, current: current, destinations: destinations,
                                   direction: direction, maximumY: maximumY, canVisit: canVisit,
                                   material: material, moved: moved,
                                   secondary: secondary, thermal: thermal, rng: rng)
        // Preserve heat when moving (like IceBehavior: write to ALL moved cells)
        let sourceHeat = thermal(source).heat
        for pos in action.moved {
            action.thermalWrites.append((pos, ThermalCellState(heat: sourceHeat, isBurning: false, burnElapsed: 0, fireElapsed: 0, steamDragPhase: 0)))
        }
        return action
    }
}