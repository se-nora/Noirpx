/// One brush stroke of a material for one tick: the disks of `radius` along the
/// line from `from` to `to` (`BrushShape.strokeRows`).
public struct PaintStroke: Equatable, Sendable {
    public let from: CellPosition
    public let to: CellPosition
    public let radius: Int
    public let material: Material
    /// Chunks the stroke may write; nil writes wherever the brush covers.
    public let clip: ChunkRegion?
    /// Cells left alone when `material` blocks the character.
    public let characterBody: CellRect?

    public init(from: CellPosition, to: CellPosition, radius: Int, material: Material,
                clip: ChunkRegion? = nil, characterBody: CellRect? = nil) {
        self.from = from
        self.to = to
        self.radius = radius
        self.material = material
        self.clip = clip
        self.characterBody = characterBody
    }
}

extension PaintStroke {
    /// Whether `other` writes a covered cell as this stroke does: same
    /// material, radius, clip and character body. Consecutive strokes of a
    /// tick that write alike are filled as one union of their rows.
    func writesAlike(_ other: PaintStroke) -> Bool {
        material == other.material && radius == other.radius
            && clip == other.clip && characterBody == other.characterBody
    }

    /// The union of the strokes' `BrushShape.strokeRows`, in ascending y then
    /// x; the ranges of one row are disjoint and not adjacent.
    static func unionRows(of strokes: ArraySlice<PaintStroke>) -> [BrushRow] {
        var rows: [BrushRow] = []
        for stroke in strokes {
            rows.append(contentsOf: BrushShape.strokeRows(from: stroke.from, to: stroke.to, radius: stroke.radius))
        }
        rows.sort { ($0.y, $0.x.lowerBound) < ($1.y, $1.x.lowerBound) }
        // Compact in place: the write index never passes the read index.
        var count = 0
        for index in rows.indices {
            let row = rows[index]
            if count > 0, rows[count - 1].y == row.y, row.x.lowerBound <= rows[count - 1].x.upperBound + 1 {
                let last = rows[count - 1]
                rows[count - 1] = BrushRow(y: last.y, x: last.x.lowerBound...max(last.x.upperBound, row.x.upperBound))
            } else {
                rows[count] = row
                count += 1
            }
        }
        rows.removeLast(rows.count - count)
        return rows
    }
}

/// Brush work queued by tick. Transient like `entityCommands`: not saved,
/// digested or replayed, and not counted toward `maxSpellCommandsPerTick`.
extension Simulation {
    /// Whether a stroke or a painted blast is still queued.
    public var hasPendingBrushWork: Bool {
        !paintStrokes.isEmpty || !paintedBlasts.isEmpty
    }

    /// Queues a stroke for `tick`. Strokes of a tick apply in enqueue order,
    /// before that tick's commands, so a command wins on a shared cell.
    public mutating func enqueuePaintStroke(_ stroke: PaintStroke, tick: UInt64) throws {
        guard tick > currentTick else {
            throw SimulationError.commandTickNotInFuture
        }
        try SimulationGrid.validate(stroke.from)
        try SimulationGrid.validate(stroke.to)
        precondition((1...BrushShape.maxRadius).contains(stroke.radius), "brush radius out of range")
        paintStrokes[tick, default: []].append(stroke)
    }

    /// Queues the painted blast of `tick`: an explosion of the brush `radius`
    /// at `paintedBlastPower(radius:)`. A tick holds at most one; returns false
    /// and changes nothing when `tick` already has one.
    @discardableResult
    public mutating func enqueuePaintedBlast(center: CellPosition, radius: Int, tick: UInt64) throws -> Bool {
        guard tick > currentTick else {
            throw SimulationError.commandTickNotInFuture
        }
        try SimulationGrid.validate(center)
        precondition((1...BrushShape.maxRadius).contains(radius), "brush radius out of range")
        guard paintedBlasts[tick] == nil else { return false }
        paintedBlasts[tick] = ExplosionInput(center: center, radius: radius,
                                             power: paintedBlastPower(radius: radius))
        return true
    }
}
