import SimulationCore

/// Tracks held mouse/touch buttons for continuous paint and wand casting.
/// Consumed once per simulation tick by the host; deterministic for tick-indexed input.
public struct HeldInput: Equatable, Sendable {
    public private(set) var paintHeld = false
    public private(set) var paintCell: CellPosition?
    public private(set) var castHeld = false
    /// Brush radius in cells (1...N, default 1). Radius 1 paints only the center cell,
    /// identical to the previous single-cell behavior.
    public private(set) var brushRadius = 1

    public init() {}

    public mutating func setPaintHeld(_ held: Bool, cell: CellPosition?) {
        paintHeld = held
        paintCell = held ? cell : nil
    }

    public mutating func updatePaintCell(_ cell: CellPosition?) {
        if paintHeld { paintCell = cell }
    }

    public mutating func setCastHeld(_ held: Bool) { castHeld = held }

    /// Sets the brush radius, clamped to 1...10.
    public mutating func setBrushRadius(_ radius: Int) {
        brushRadius = max(1, min(10, radius))
    }

    public mutating func reset() { self = HeldInput() }

    /// Material paint to enqueue this tick: one entry per footprint cell, centered on
    /// `paintCell`. Radius 1 yields exactly `[paintCell]` (identical to before).
    public func paintThisTick(material: SimulationCore.Material, activeChunks: ChunkRegion? = nil) -> [(CellPosition, SimulationCore.Material)] {
        guard paintHeld, let paintCell else { return [] }
        return BrushFootprint.cells(center: paintCell, radius: brushRadius, activeChunks: activeChunks)
            .map { ($0, material) }
    }

    /// Whether a cast should be attempted this tick given held state and current casting.
    public func shouldAttemptCast(isCasting: Bool) -> Bool {
        castHeld && !isCasting
    }

    /// Whether a cast should be stopped this tick given held state and current casting.
    public func shouldStopCast(isCasting: Bool) -> Bool {
        !castHeld && isCasting
    }
}

/// Deterministic brush footprint: a centered square (Chebyshev distance) with stable
/// sorted cell order. Cells are clipped to `Simulation.coordinateBounds` and deduplicated.
/// Radius 1 returns only the center cell (identical to the previous single-cell paint).
public enum BrushFootprint {
    /// Cells whose Chebyshev distance from `center` is strictly less than `radius`
    /// (i.e., `max(|dx|,|dy|) < radius`), clipped to the simulation coordinate bounds,
    /// optionally further clipped to `activeChunks`, sorted by (y, x), deduped.
    public static func cells(center: CellPosition, radius: Int, activeChunks: ChunkRegion? = nil) -> [CellPosition] {
        let r = max(1, radius)
        var seen: Set<CellPosition> = []
        var cells: [CellPosition] = []
        for dy in -(r - 1)...(r - 1) {
            for dx in -(r - 1)...(r - 1) {
                // Chebyshev distance: max(|dx|,|dy|) < r. Given the loop bounds
                // -(r-1)...(r-1), this is always true; the check is kept for clarity.
                guard max(abs(dx), abs(dy)) < r else { continue }
                let x = center.x + dx
                let y = center.y + dy
                guard Simulation.coordinateBounds.contains(x),
                      Simulation.coordinateBounds.contains(y) else { continue }
                let cell = CellPosition(x: x, y: y)
                // Clip to activeChunks if provided
                if let activeChunks {
                    let chunkPos = ChunkPosition(cell: cell)
                    guard activeChunks.contains(chunkPos) else { continue }
                }
                guard seen.insert(cell).inserted else { continue }
                cells.append(cell)
            }
        }
        cells.sort { $0.y != $1.y ? $0.y < $1.y : $0.x < $1.x }
        return cells
    }
}