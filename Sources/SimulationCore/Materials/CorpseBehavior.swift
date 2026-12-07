/// Creature remains: a flammable powder that settles like sand and burns out
/// into ash, leaving a flame in the empty cell above.
final class CorpseBehavior: FlammableBehavior, @unchecked Sendable {
    private static let movement = SandBehavior()
    override var hardness: Int { 20 }
    override var ignitionThreshold: UInt16? { 60 }
    override var burnoutAge: UInt16 { 40 }
    override var isPowder: Bool { true }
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
                          rng: () -> Bool = { false }) -> MaterialAction {
        var moved = moved
        var reaction = super.resolve(source: source, current: current, destinations: secondary,
                                     direction: direction, maximumY: maximumY, canVisit: canVisit,
                                     material: material, moved: moved, secondary: [], thermal: thermal, rng: rng)
        // Burnout leaves cold ash in place and a fresh flame in the empty cell above.
        if let burnout = reaction.writes.firstIndex(where: { $0.0 == source && $0.1 == .empty }) {
            reaction.writes[burnout] = (source, .ash)
            reaction.thermalWrites.append((source, .zero))
            let above = CellPosition(x: source.x, y: source.y + 1)
            if canVisit(above), material(above) == .empty, !moved.contains(above) {
                reaction.writes.append((above, .fire))
                reaction.thermalWrites.append((above, ThermalCellState()))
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
            moved: moved, secondary: [], thermal: thermal, rng: rng
        )
        if let destination = movement.thermalTransfers.first?.destination {
            reaction.thermalWrites = reaction.thermalWrites.map {
                ($0.0 == source ? destination : $0.0, $0.1)
            }
        }
        reaction.writes.append(contentsOf: movement.writes)
        reaction.moved.append(contentsOf: movement.moved)
        reaction.thermalTransfers.append(contentsOf: movement.thermalTransfers)
        return reaction
    }
}
