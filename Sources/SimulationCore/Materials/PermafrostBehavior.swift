/// Frozen soil: settles like a powder and melts to water beside fire, lava or a
/// neighbor hotter than its melt point.
final class PermafrostBehavior: MovingBehavior, @unchecked Sendable {
    /// Cells scanned for a heat source.
    private static let neighborOffsets = [(-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)]

    /// Heat threshold above which permafrost melts to water: the permafrost row's meltPoint.
    static var meltThreshold: UInt16 {
        guard let point = Material.permafrost.properties.meltPoint else {
            preconditionFailure("The permafrost row declares no meltPoint")
        }
        return point
    }

    override func canDisplace(_ material: Material, dy: Int) -> Bool {
        material == .water || material == .oil
    }
    override func offsets(direction: Int) -> MoveOffsets {
        MoveOffsets((0, -1), (direction, -1), (-direction, -1))
    }

    override func resolve(source: CellPosition, current: Material, destinations: [CellPosition],
                          direction: Int, maximumY: Int, canVisit: (CellPosition) -> Bool,
                          material: (CellPosition) -> Material,
                          moved: MovedTracker,
                          secondary: [CellPosition],
                          thermal: (CellPosition) -> ThermalCellState,
                          rng: () -> Bool = { false }) -> MaterialAction {
        let hasHeatSource = Self.neighborOffsets.contains { dx, dy in
            let target = CellPosition(x: source.x + dx, y: source.y + dy)
            guard canVisit(target) else { return false }
            let neighbor = material(target)
            if neighbor == .fire || neighbor == .lava { return true }
            // Slime counts its turns in the heat field; that is no warmth.
            if neighbor == .slime { return false }
            return thermal(target).heat > Self.meltThreshold
        }
        if hasHeatSource {
            return MaterialAction(writes: [(source, .water)], moved: [source],
                                  thermalWrites: [(source, .zero)])
        }
        return super.resolve(source: source, current: current, destinations: destinations,
                             direction: direction, maximumY: maximumY, canVisit: canVisit,
                             material: material, moved: moved,
                             secondary: secondary, thermal: thermal, rng: rng)
    }
}
