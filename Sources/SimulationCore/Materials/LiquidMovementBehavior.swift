class LiquidMovementBehavior: MovingBehavior, @unchecked Sendable {
    /// A liquid mover that reads the water row.
    convenience init() {
        self.init(material: .water)
    }

    override func destinations(source: CellPosition, direction: Int,
                               canVisit: (CellPosition) -> Bool,
                               material: (CellPosition) -> Material,
                               rng: () -> Bool = { false }) -> [CellPosition] {
        let down = CellPosition(x: source.x, y: source.y - 1)
        let diagLeft = CellPosition(x: source.x - 1, y: source.y - 1)
        let diagRight = CellPosition(x: source.x + 1, y: source.y - 1)
        let left = CellPosition(x: source.x - 1, y: source.y)
        let right = CellPosition(x: source.x + 1, y: source.y)

        var ordered: [CellPosition] = [down]

        // Diagonals in random order each attempt, independent of `direction`.
        if rng() {
            ordered.append(contentsOf: [diagLeft, diagRight])
        } else {
            ordered.append(contentsOf: [diagRight, diagLeft])
        }

        // Horizontals in random order each attempt, independent of `direction`.
        if rng() {
            ordered.append(contentsOf: [left, right])
        } else {
            ordered.append(contentsOf: [right, left])
        }

        return ordered.compactMap { target in
            guard canVisit(target) else { return nil }
            let dx = target.x - source.x, dy = target.y - source.y
            if dx != 0 && dy != 0 {
                // Diagonal move: require the side cell (straight down the axis of travel) to be empty.
                let side = CellPosition(x: source.x + dx, y: source.y)
                guard canVisit(side), material(side) == .empty else { return nil }
            }
            let targetMaterial = material(target)
            return targetMaterial == .empty || canDisplace(targetMaterial, dy: dy) ? target : nil
        }
    }
}