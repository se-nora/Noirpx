class MovingBehavior: MaterialBehavior, @unchecked Sendable {
    override var acts: Bool { true }
    override var usesDirection: Bool { true }
    func canDisplace(_ material: Material, dy: Int) -> Bool { false }

    func offsets(direction: Int) -> MoveOffsets { MoveOffsets() }

    /// Maximum number of powder cells scanned above a cell when computing pressure.
    /// Caps the per-cell scan cost so tall piles don't dominate the tick budget.
    static let pressureMaxHeight: Int = 64

    /// Pressure threshold above which a supported powder cell attempts horizontal spread.
    static let pressureThreshold: Int = 2

    override func destinations(source: CellPosition, direction: Int,
                               canVisit: (CellPosition) -> Bool,
                               material: (CellPosition) -> Material,
                               rng: () -> Bool = { false }) -> [CellPosition] {
        let offsets = self.offsets(direction: direction)

        // Compute pressure for powders: count same-material cells directly above.
        // High pressure = deep in a pile.
        let hasPressure = isPowder && computePressure(
            source: source,
            material: material,
            currentMaterial: material(source),
            canVisit: canVisit
        ) >= Self.pressureThreshold

        // Only open targets are stored, so a blocked cell allocates nothing.
        // resolve() takes the first valid one: straight down always comes first,
        // so powder falls straight down whenever possible.
        var targets: [CellPosition] = []
        for index in 0..<offsets.count where offsets[index] == (0, -1) {
            let target = CellPosition(x: source.x, y: source.y - 1)
            if isOpen(target, from: source, canVisit: canVisit, material: material) {
                targets.append(target)
            }
        }

        // Pressured powder spreads horizontally only when down is blocked.
        if hasPressure {
            let ahead = CellPosition(x: source.x + direction, y: source.y)
            if isOpen(ahead, from: source, canVisit: canVisit, material: material) {
                targets.append(ahead)
            }
            let behind = CellPosition(x: source.x - direction, y: source.y)
            if isOpen(behind, from: source, canVisit: canVisit, material: material) {
                targets.append(behind)
            }
        }

        // Diagonals (and any other offsets like fast-fall for gunpowder) last.
        for index in 0..<offsets.count where offsets[index] != (0, -1) {
            let (dx, dy) = offsets[index]
            let target = CellPosition(x: source.x + dx, y: source.y + dy)
            if isOpen(target, from: source, canVisit: canVisit, material: material) {
                targets.append(target)
            }
        }
        return targets
    }

    /// Whether a cell at `source` may move into `target`.
    private func isOpen(_ target: CellPosition, from source: CellPosition,
                        canVisit: (CellPosition) -> Bool,
                        material: (CellPosition) -> Material) -> Bool {
        guard canVisit(target) else { return false }
        // Diagonal moves: powders only need the diagonal target empty;
        // liquids and other movers also require the side cell empty.
        if target.x != source.x && target.y != source.y && !isPowder {
            let side = CellPosition(x: target.x, y: source.y)
            guard canVisit(side), material(side) == .empty else { return false }
        }
        let targetMaterial = material(target)
        return targetMaterial == .empty || canDisplace(targetMaterial, dy: target.y - source.y)
    }

    /// Counts consecutive same-material powder cells directly above `source` in the same column,
    /// capped at `pressureMaxHeight`. Uses only grid state (no RNG) for determinism.
    private func computePressure(
        source: CellPosition,
        material: (CellPosition) -> Material,
        currentMaterial: Material,
        canVisit: (CellPosition) -> Bool
    ) -> Int {
        var pressure = 0
        for dy in 1...Self.pressureMaxHeight {
            let above = CellPosition(x: source.x, y: source.y + dy)
            guard canVisit(above) else { break }
            if material(above) == currentMaterial {
                pressure += 1
                if pressure >= Self.pressureThreshold {
                    return pressure
                }
            } else {
                break // Stop at first non-matching material
            }
        }
        return pressure
    }

    override func resolve(source: CellPosition, current: Material, destinations: [CellPosition],
                          direction: Int, maximumY: Int, canVisit: (CellPosition) -> Bool,
                          material: (CellPosition) -> Material,
                          moved: MovedTracker,
                          secondary: [CellPosition],
                          thermal: (CellPosition) -> ThermalCellState,
                          ambient: Int16,
                          rng: () -> Bool = { false }) -> MaterialAction {
        for destination in destinations {
            if destination.x != source.x && destination.y != source.y && !isPowder {
                let side = CellPosition(x: destination.x, y: source.y)
                guard canVisit(side), material(side) == .empty else { continue }
            }
            let target = material(destination)
            var displaced: CellPosition?
            if canDisplace(target, dy: destination.y - source.y) && !moved.contains(destination) {
                displaced = MaterialMovement.displacedLiquidDestination(
                    source: source, destination: destination, direction: direction,
                    maximumY: maximumY, canVisit: canVisit, material: material, rng: rng
                )
            } else if target != .empty {
                continue
            }
            guard target == .empty || displaced != nil else { continue }
            var action = MaterialAction(writes: [(source, .empty), (destination, current)],
                                        moved: [destination],
                                        thermalTransfers: [(source, destination)])
            if let displaced {
                action.writes.append((displaced, target))
                action.moved.append(displaced)
                action.thermalTransfers.append((destination, displaced))
            }
            return action
        }
        return MaterialAction()
    }
}