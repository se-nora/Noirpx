class MovingBehavior: MaterialBehavior, @unchecked Sendable {
    override var acts: Bool { true }
    override var usesDirection: Bool { true }
    func canDisplace(_ material: Material, dy: Int) -> Bool { false }

    func offsets(direction: Int) -> [(Int, Int)] { [] }

    /// Maximum number of powder cells scanned above a cell when computing pressure.
    /// Caps the per-cell scan cost so tall piles don't dominate the tick budget.
    static let pressureMaxHeight: Int = 64

    /// Pressure threshold above which a supported powder cell attempts horizontal spread.
    static let pressureThreshold: Int = 2

    override func destinations(source: CellPosition, direction: Int,
                               canVisit: (CellPosition) -> Bool,
                               material: (CellPosition) -> Material,
                               rng: () -> Bool = { false }) -> [CellPosition] {
        let currentMaterial = material(source)
        let baseOffsets = offsets(direction: direction)

        // Compute pressure for powders: count same-material cells directly above.
        // High pressure = deep in a pile. Cells with pressure try horizontal only
        // once down is blocked (resolve iterates destinations in order). Down is
        // always tried first so powder falls straight down whenever possible.
        var pressureOffsets: [(Int, Int)] = []
        var hasPressure = false
        if isPowder {
            let pressure = computePressure(
                source: source,
                material: material,
                currentMaterial: currentMaterial,
                canVisit: canVisit
            )
            if pressure >= Self.pressureThreshold {
                // Horizontal moves tried first, in direction priority
                pressureOffsets = [(direction, 0), (-direction, 0)]
                hasPressure = true
            }
        }

        // Combine offsets: ALWAYS try down first, then horizontal (only if pressured),
        // then diagonals. The resolve() iteration picks the first valid move, so
        // pressured powder only spreads horizontally when down is blocked.
        var allOffsets: [(Int, Int)] = []

        // ALWAYS try down first (straight down)
        let downOffsets = baseOffsets.filter { $0.1 == -1 && $0.0 == 0 }
        allOffsets.append(contentsOf: downOffsets)

        // For pressured powder: try horizontal ONLY after down
        // (when down blocked, resolve() will skip to horizontal)
        if hasPressure {
            allOffsets.append(contentsOf: pressureOffsets)
        }

        // Diagonals (and any other offsets like fast-fall for gunpowder) last
        let otherOffsets = baseOffsets.filter { !($0.1 == -1 && $0.0 == 0) }
        allOffsets.append(contentsOf: otherOffsets)

        // Filter through existing logic
        return allOffsets.compactMap { dx, dy in
            let target = CellPosition(x: source.x + dx, y: source.y + dy)
            guard canVisit(target) else { return nil }
            // Diagonal moves: powders only need the diagonal target empty;
            // liquids and other movers also require the side cell empty.
            if dx != 0 && dy != 0 && !isPowder {
                let side = CellPosition(x: source.x + dx, y: source.y)
                guard canVisit(side), material(side) == .empty else { return nil }
            }
            let targetMaterial = material(target)
            return targetMaterial == .empty || canDisplace(targetMaterial, dy: dy) ? target : nil
        }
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