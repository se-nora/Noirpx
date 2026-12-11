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
