final class BloodBehavior: FlammableBehavior, @unchecked Sendable {
    private static let movement = LiquidMovementBehavior(material: .blood)
    override var usesDirection: Bool { true }

    func canDisplace(_ material: Material, dy: Int) -> Bool {
        material == .oil && dy < 0
    }

    override func destinations(source: CellPosition, direction: Int,
                               canVisit: (CellPosition) -> Bool,
                               material: (CellPosition) -> Material,
                               rng: () -> Bool = { false }) -> [CellPosition] {
        Self.movement.destinations(source: source, direction: direction,
                                   canVisit: canVisit, material: material, rng: rng)
    }

    override func secondaryDestinations(source: CellPosition, direction: Int,
                                        canVisit: (CellPosition) -> Bool,
                                        material: (CellPosition) -> Material,
                                        rng: () -> Bool = { false }) -> [CellPosition] {
        super.destinations(source: source, direction: direction, canVisit: canVisit, material: material, rng: rng)
    }

    override func resolve(source: CellPosition, current: Material, destinations: [CellPosition],
                          direction: Int, maximumY: Int, canVisit: (CellPosition) -> Bool,
                          material: (CellPosition) -> Material,
                          moved: MovedTracker,
                          secondary: [CellPosition],
                          thermal: (CellPosition) -> ThermalCellState,
                          ambient: Int16,
                          rng: () -> Bool = { false }) -> MaterialAction {
        var moved = moved
        // Blood + slime mixing: adjacent blood and slime consume each other
        // with seeded probability (direction gate + coordinate hash).
        // Both become empty; no new material IDs; no digest drift.
        let bloodSlimeNeighbors = [(0, -1), (-1, 0), (1, 0), (0, 1)]
            .map { CellPosition(x: source.x + $0.0, y: source.y + $0.1) }
            .filter { canVisit($0) && material($0) == .slime }
        if let target = bloodSlimeNeighbors.first,
           (source.x & 3) == 0 {
            var action = MaterialAction()
            action.writes.append((source, .empty))
            action.writes.append((target, .empty))
            action.moved.append(source)
            action.moved.append(target)
            action.thermalWrites.append((source, nil))
            action.thermalWrites.append((target, nil))
            return action
        }
        var reaction = super.resolve(source: source, current: .blood,
                                     destinations: secondary, direction: direction,
                                     maximumY: maximumY, canVisit: canVisit, material: material,
                                     moved: moved, secondary: [], thermal: thermal, ambient: ambient, rng: rng)
        let isWaterReaction = reaction.writes.contains { write in
            secondary.contains(write.0) && write.1 == .steam
        }
        let isBurnout = reaction.writes.contains { $0.0 == source && $0.1 == .empty }
        if reaction.moved.contains(source) || isBurnout || isWaterReaction {
            return reaction
        }
        moved.formUnion(reaction.moved)
        let movement = Self.movement.resolve(
            source: source, current: .blood, destinations: destinations, direction: direction,
            maximumY: maximumY, canVisit: canVisit, material: material,
            moved: moved, secondary: [], thermal: thermal, ambient: ambient, rng: rng)
        reaction.append(movement: movement, of: source)
        return reaction
    }
}