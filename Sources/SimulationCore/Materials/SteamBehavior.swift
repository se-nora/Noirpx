// Steam rises through empty cells and liquids (water, oil), spreads sideways into
// empty cells along ceilings, cools by 1 heat per processed turn, and condenses
// into water (zero thermal state) when its heat drops below 50 after cooling.
// Steam never displaces solids and never moves down.
//
// This type holds Steam's constants and movement candidates;
// `MaterialVelocityResolver` moves it. Steam has per-tick upward Q8 acceleration
// and a terminal velocity. Cooling and condensation take precedence over
// movement, and the first blocked upward liquid uses the push-up-or-swap
// behavior: the liquid goes to an empty side of the cell Steam enters or up its
// liquid column, else it swaps places with Steam. Movement neither reads nor
// changes `steamDragPhase`.
final class SteamBehavior: MovingBehavior, @unchecked Sendable {
    override var acts: Bool { true }
    override var usesDirection: Bool { true }
    /// Condensation threshold: steam condenses to water when its heat drops
    /// below this after cooling. The steam row's condensationPoint.
    static var condensationThreshold: UInt16 {
        guard let point = Material.steam.properties.condensationPoint else {
            preconditionFailure("The steam row declares no condensationPoint")
        }
        return point
    }

    override func initialThermalState() -> ThermalCellState {
        ThermalCellState(heat: 1000)
    }

    /// Steam created by explosion conversion: warm but not burning.
    static let explosionSteamThermalState = ThermalCellState(heat: 200)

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
