enum MaterialMovement {
    /// Hard cap on how many cells the displaced-liquid upward scan may visit.
    /// Legitimate displacements resolve within a few cells; anything beyond
    /// this cap indicates a pathological column and must not spin the tick.
    private static let maxDisplacedLiquidScanCells = 256

    static func displacedLiquidDestination(
        source: CellPosition, destination: CellPosition, direction: Int, maximumY: Int,
        canVisit: (CellPosition) -> Bool, material: (CellPosition) -> Material,
        rng: () -> Bool
    ) -> CellPosition? {
        func available(_ position: CellPosition) -> Bool {
            canVisit(position) && (position == source || material(position) == .empty)
        }
        let tryLeftFirst = rng()
        for dx in tryLeftFirst ? [-1, 1] : [1, -1] {
            let side = CellPosition(x: destination.x + dx, y: destination.y)
            if available(side) { return side }
        }
        guard destination.y < maximumY else { return nil }
        var scanned = 0
        for y in (destination.y + 1)...maximumY {
            let above = CellPosition(x: destination.x, y: y)
            guard canVisit(above) else { return nil }
            if available(above) { return above }
            // Blocked by solid/liquid material - cannot displace through it
            if material(above) != .empty { return nil }
            scanned += 1
            guard scanned < Self.maxDisplacedLiquidScanCells else { return nil }
        }
        return nil
    }
}
