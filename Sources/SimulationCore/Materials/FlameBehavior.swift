// Shared by stationary flames and burning flammable cells. Candidate order is
// rotated by source age, but an already heated target is completed first.
class FlameBehavior: ReactiveBehavior, @unchecked Sendable {
    /// Heat deposited into water when a flame/flammable cell is quenched to steam.
    /// Shared by FireBehavior and FlammableBehavior; one declaration point.
    static let steamQuenchHeat: UInt16 = 200

    /// The eight surrounding cells, shared by the heat and charring rules.
    static let neighborOffsets: [(Int, Int)] = [
        (-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)
    ]

    override func accepts(_ material: Material) -> Bool {
        material == .water || MaterialBehavior.forMaterial(material).ignitionThreshold != nil
    }

    override func destinations(source: CellPosition, direction: Int,
                               canVisit: (CellPosition) -> Bool,
                               material: (CellPosition) -> Material,
                               rng: () -> Bool = { false }) -> [CellPosition] {
        let cardinal = super.destinations(source: source, direction: direction,
                                          canVisit: canVisit, material: material, rng: rng)
        let diagonal = [(-1, -1), (1, -1), (-1, 1), (1, 1)].compactMap { dx, dy in
            let target = CellPosition(x: source.x + dx, y: source.y + dy)
            return canVisit(target) && MaterialBehavior.forMaterial(material(target)).ignitionThreshold != nil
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
                && MaterialBehavior.forMaterial(material($0)).ignitionThreshold != nil
        }
        guard !eligible.isEmpty else { return }
        let start = Int(age) % eligible.count
        let rotated = Array(eligible[start...] + eligible[..<start])
        let target = rotated.max { thermal($0).heat < thermal($1).heat }!
        let reaction = MaterialBehavior.forMaterial(material(target)).receiveHeat(
            at: target, state: thermal(target), amount: 40, canVisit: canVisit, material: material
        )
        action.writes.append(contentsOf: reaction.writes)
        action.thermalTransfers.append(contentsOf: reaction.thermalTransfers)
        action.thermalWrites.append(contentsOf: reaction.thermalWrites)
        action.moved.append(contentsOf: reaction.moved)
    }
}