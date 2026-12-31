// Shared by stationary flames and burning flammable cells. Candidate order is
// rotated by source age, but an already heated target is completed first: the
// warmest in whole `ContactHeat.unit`s, so that the few energy units a cell
// gained or lost by conduction do not change the order.
class FlameBehavior: ReactiveBehavior, @unchecked Sendable {
    /// The eight surrounding cells, shared by the heat and melting rules.
    static let neighborOffsets: [(Int, Int)] = [
        (-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)
    ]

    override func accepts(_ material: Material) -> Bool {
        material == .water || material.properties.isFlammable
    }

    override func destinations(source: CellPosition, direction: Int,
                               canVisit: (CellPosition) -> Bool,
                               material: (CellPosition) -> Material,
                               rng: () -> Bool = { false }) -> [CellPosition] {
        let cardinal = super.destinations(source: source, direction: direction,
                                          canVisit: canVisit, material: material, rng: rng)
        let diagonal = [(-1, -1), (1, -1), (-1, 1), (1, 1)].compactMap { dx, dy in
            let target = CellPosition(x: source.x + dx, y: source.y + dy)
            return canVisit(target) && material(target).properties.isFlammable
                ? target : nil
        }
        return cardinal + diagonal
    }

    func isCardinal(_ target: CellPosition, to source: CellPosition) -> Bool {
        abs(target.x - source.x) + abs(target.y - source.y) == 1
    }

    func spread(destinations: [CellPosition], age: UInt16, canVisit: (CellPosition) -> Bool,
                material: (CellPosition) -> Material, thermal: (CellPosition) -> ThermalCellState,
                moved: MovedTracker, action: inout MaterialAction) {
        guard age >= 2 else { return }
        let eligible = destinations.filter {
            !moved.contains($0) && !thermal($0).isBurning
                && material($0).properties.isFlammable
        }
        guard !eligible.isEmpty else { return }
        let start = Int(age) % eligible.count
        let rotated = Array(eligible[start...] + eligible[..<start])
        func warmth(_ position: CellPosition) -> Int {
            (ContactHeat.storedEnergy(of: material(position), state: thermal(position)) + ContactHeat.unit / 2)
                / ContactHeat.unit
        }
        let target = rotated.max { warmth($0) < warmth($1) }!
        let reaction = MaterialBehavior.forMaterial(material(target)).receiveHeat(
            at: target, state: thermal(target), energy: ContactHeat.gift, canVisit: canVisit,
            material: material, thermal: thermal
        ).action
        action.writes.append(contentsOf: reaction.writes)
        action.thermalTransfers.append(contentsOf: reaction.thermalTransfers)
        action.thermalWrites.append(contentsOf: reaction.thermalWrites)
        action.moved.append(contentsOf: reaction.moved)
        action.phaseChange = reaction.phaseChange
    }
}