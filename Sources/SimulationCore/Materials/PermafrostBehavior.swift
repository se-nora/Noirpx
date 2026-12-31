/// Frozen soil: settles like a powder and melts to water on the turn it touches
/// fire or lava, which pays for it. Any other melting is the heat exchange pass's.
final class PermafrostBehavior: MovingBehavior, @unchecked Sendable {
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
                          ambient: Int16,
                          rng: () -> Bool = { false }) -> MaterialAction {
        if let melting = ContactHeat.meltingAction(source: source, current: current, canVisit: canVisit,
                                                   material: material, thermal: thermal) {
            return melting
        }
        return super.resolve(source: source, current: current, destinations: destinations,
                             direction: direction, maximumY: maximumY, canVisit: canVisit,
                             material: material, moved: moved,
                             secondary: secondary, thermal: thermal, ambient: ambient, rng: rng)
    }
}
