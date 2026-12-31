// Steam rises through empty cells and liquids (water, oil) and spreads sideways into
// empty cells along ceilings. Steam never displaces solids and never moves down. It
// cools and condenses in the heat exchange pass, not here.
//
// This type holds Steam's constants and movement candidates;
// `MaterialVelocityResolver` moves it. Steam has per-tick upward Q8 acceleration
// and a terminal velocity. The first blocked upward liquid uses the push-up-or-swap
// behavior: the liquid goes to an empty side of the cell Steam enters or up its
// liquid column, else it swaps places with Steam. Movement neither reads nor
// changes `steamDragPhase`.
final class SteamBehavior: MovingBehavior, @unchecked Sendable {
    override var acts: Bool { true }
    override var usesDirection: Bool { true }

    /// Steam created by explosion conversion: as hot as steam boiled from water.
    static let explosionSteamThermalState = ThermalCellState(temperature: ThermalCellState.temperature(celsius: 100))

    override func offsets(direction: Int) -> MoveOffsets {
        MoveOffsets((0, 1), (direction, 1), (-direction, 1), (direction, 0), (-direction, 0))
    }

    override func destinations(source: CellPosition, direction: Int,
                               canVisit: (CellPosition) -> Bool,
                               material: (CellPosition) -> Material,
                               rng: () -> Bool = { false }) -> [CellPosition] {
        // Include empty cells and liquid cells (water, oil) when moving upward.
        // Sideways destinations only if empty (for ceiling spreading).
        var result: [CellPosition] = []
        let offsets = self.offsets(direction: direction)
        for index in 0..<offsets.count {
            let (dx, dy) = offsets[index]
            let target = CellPosition(x: source.x + dx, y: source.y + dy)
            guard canVisit(target) else { continue }
            if dx != 0 && dy != 0 {
                // Diagonal: require side cell empty
                let side = CellPosition(x: source.x + dx, y: source.y)
                guard canVisit(side), material(side) == .empty else { continue }
            }
            let targetMaterial = material(target)
            if targetMaterial == .empty {
                result.append(target)
            } else if dy > 0 && (targetMaterial == .water || targetMaterial == .oil) {
                // Can displace liquids when moving upward
                result.append(target)
            }
        }
        return result
    }
}
