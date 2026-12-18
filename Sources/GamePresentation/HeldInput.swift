import SimulationCore

/// Tracks held mouse/touch buttons for continuous paint and wand casting.
/// Consumed once per simulation tick by the host; deterministic for tick-indexed input.
public struct HeldInput: Equatable, Sendable {
    public private(set) var paintHeld = false
    public private(set) var paintCell: CellPosition?
    /// Paint press edge: set when paint goes from released to held and kept
    /// until the worker consumes it, so a quick tap with the explosion brush
    /// still fires.
    public private(set) var paintPressed = false
    /// The cell under the cursor at the paint press.
    public private(set) var paintPressCell: CellPosition?
    public private(set) var castHeld = false
    /// Cast press edge: set when cast goes from released to held and kept
    /// until the worker consumes it, so a press released before the next
    /// tick (a quick tap) still starts a cast.
    public private(set) var castPressed = false
    /// Brush radius in cells (1...`BrushShape.maxRadius`, default 1). Radius 1 paints
    /// only the center cell, identical to the previous single-cell behavior.
    public private(set) var brushRadius = 1

    public init() {}

    public mutating func setPaintHeld(_ held: Bool, cell: CellPosition?) {
        if held && !paintHeld { latchPaintPress(cell: cell) }
        paintHeld = held
        paintCell = held ? cell : nil
    }

    public mutating func updatePaintCell(_ cell: CellPosition?) {
        if paintHeld { paintCell = cell }
    }

    /// Records a paint press without changing the held state (used to carry
    /// an unconsumed press into a newer payload).
    public mutating func latchPaintPress(cell: CellPosition?) {
        paintPressed = true
        paintPressCell = cell
    }

    /// Clears the paint press edge once a tick has consumed it.
    public mutating func clearPaintPress() {
        paintPressed = false
        paintPressCell = nil
    }

    public mutating func setCastHeld(_ held: Bool) {
        if held && !castHeld { castPressed = true }
        castHeld = held
    }

    /// Records a cast press without changing the held state (used to carry
    /// an unconsumed press into a newer payload).
    public mutating func latchCastPress() { castPressed = true }

    /// Clears the cast press edge once a tick has consumed it.
    public mutating func clearCastPress() { castPressed = false }

    /// Sets the brush radius, clamped to 1...`BrushShape.maxRadius`.
    public mutating func setBrushRadius(_ radius: Int) {
        brushRadius = max(1, min(BrushShape.maxRadius, radius))
    }

    public mutating func reset() { self = HeldInput() }

    /// Material paint to enqueue this tick: one entry per footprint cell, centered on
    /// `paintCell`. Radius 1 yields exactly `[paintCell]` (identical to before).
    public func paintThisTick(material: SimulationCore.Material, activeChunks: ChunkRegion? = nil) -> [(CellPosition, SimulationCore.Material)] {
        guard paintHeld, let paintCell else { return [] }
        return BrushFootprint.cells(center: paintCell, radius: brushRadius, activeChunks: activeChunks)
            .map { ($0, material) }
    }

    /// Whether a cast should be attempted this tick: cast is held or was
    /// pressed since the last tick, no cast sequence is running, and the
    /// player's statuses do not block attack. A press dropped while blocked is
    /// not buffered; a held cast fires on the first unblocked tick.
    public func shouldAttemptCast(isCasting: Bool, attackBlocked: Bool = false) -> Bool {
        (castHeld || castPressed) && !isCasting && !attackBlocked
    }

    /// Whether a cast should be stopped this tick given held state and current casting.
    public func shouldStopCast(isCasting: Bool) -> Bool {
        !castHeld && isCasting
    }
}

/// Deterministic brush footprint: a centered circle (Euclidean distance) with stable
/// sorted cell order. Cells are clipped to `Simulation.coordinateBounds` and deduplicated.
/// Radius 1 returns only the center cell (identical to the previous single-cell paint).
public enum BrushFootprint {
    /// Cells whose Euclidean distance from `center` is strictly less than `radius`
    /// (i.e., `dx*dx + dy*dy < radius*radius`), clipped to the simulation coordinate bounds,
    /// optionally further clipped to `activeChunks`, sorted by (y, x), deduped.
    public static func cells(center: CellPosition, radius: Int, activeChunks: ChunkRegion? = nil) -> [CellPosition] {
        let r = max(1, radius)
        let r2 = r * r
        var seen: Set<CellPosition> = []
        var cells: [CellPosition] = []
        for dy in -(r - 1)...(r - 1) {
            for dx in -(r - 1)...(r - 1) {
                // Euclidean distance: dx*dx + dy*dy < r*r
                guard dx*dx + dy*dy < r2 else { continue }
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