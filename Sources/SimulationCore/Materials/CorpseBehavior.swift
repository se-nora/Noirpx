/// Creature remains: a flammable powder that settles like sand and burns out
/// into ash, leaving a flame in the empty cell above.
final class CorpseBehavior: FlammableBehavior, @unchecked Sendable {
    private static let movement = SandBehavior(material: .sand)
    override var usesDirection: Bool { true }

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
                          material: (CellPosition) -> Material, moved: MovedTracker,
                          secondary: [CellPosition],
                          thermal: (CellPosition) -> ThermalCellState,
                          ambient: Int16,
                          rng: () -> Bool = { false }) -> MaterialAction {
        var moved = moved
        var reaction = super.resolve(source: source, current: current, destinations: secondary,
                                     direction: direction, maximumY: maximumY, canVisit: canVisit,
                                     material: material, moved: moved, secondary: [], thermal: thermal, ambient: ambient, rng: rng)
        // Burnout leaves cold ash in place and a fresh flame in the empty cell above.
        if let burnout = reaction.writes.firstIndex(where: { $0.0 == source && $0.1 == .empty }) {
            reaction.writes[burnout] = (source, .ash)
            reaction.thermalWrites.append((source, nil))
            let above = CellPosition(x: source.x, y: source.y + 1)
            if canVisit(above), material(above) == .empty, !moved.contains(above) {
                reaction.writes.append((above, .fire))
                reaction.thermalWrites.append((above, nil))
                reaction.moved.append(above)
            }
            return reaction
        }
        // Water reaction (steam created at cardinal neighbor) consumes this turn;
        // otherwise reaction precedes movement.
        let isWaterReaction = reaction.writes.contains { write in
            secondary.contains(write.0) && write.1 == .steam
        }
        if reaction.moved.contains(source) || isWaterReaction {
            return reaction
        }
        moved.formUnion(reaction.moved)
        let movement = Self.movement.resolve(
            source: source, current: current, destinations: destinations, direction: direction,
            maximumY: maximumY, canVisit: canVisit, material: material,
            moved: moved, secondary: [], thermal: thermal, ambient: ambient, rng: rng
        )
        reaction.append(movement: movement, of: source)
        return reaction
    }
}
