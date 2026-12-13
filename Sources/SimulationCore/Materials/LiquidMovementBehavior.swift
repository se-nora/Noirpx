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

        // Diagonals, then horizontals, each pair in random order every attempt and
        // independent of `direction`. One literal keeps the candidate list a single
        // fixed-size array the optimizer can keep off the heap.
        let diagonals = rng() ? (diagLeft, diagRight) : (diagRight, diagLeft)
        let horizontals = rng() ? (left, right) : (right, left)
        let ordered = [down, diagonals.0, diagonals.1, horizontals.0, horizontals.1]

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