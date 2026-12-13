import SimulationCore

/// The camera that drives a `StreamedRun`'s residency: a
/// `StreamedRun.viewEdgeCells`-square `FixtureViewport` centered on the run's
/// focus, and one `ViewportTracker.update` per call over the visible chunks
/// grown by `StreamedWorld.priorityKeepGap` on each side.
///
/// The view models the largest view any host draws, not a drawable's size,
/// so residency depends on the focus sequence alone. Start each run with a
/// fresh camera and call `residency(focus:)` once per run step, as the
/// run's `residency` input:
/// `var camera = StreamedRunCamera()` and `{ camera.residency(focus: $0) }`,
/// or hand a fresh camera to a consumer that takes a
/// `StreamedRunResidencySource`.
public struct StreamedRunCamera: StreamedRunResidencySource {
    private var tracker = ViewportTracker()

    public init() {}

    /// The `StreamedRun.viewEdgeCells`-square view centered on `focus`,
    /// unclamped (the run's focus is already clamped into the world).
    public static func viewport(focus: CellPosition) -> FixtureViewport {
        let edge = Double(StreamedRun.viewEdgeCells)
        guard let viewport = FixtureViewport(drawableWidth: edge, drawableHeight: edge, center: focus,
                                             longEdgeCells: StreamedRun.viewEdgeCells) else {
            preconditionFailure("focus \(focus) is outside the simulation's coordinate bounds")
        }
        return viewport
    }

    /// Every chunk the view centered on `focus` intersects.
    public static func visibleChunks(focus: CellPosition) -> ChunkRegion {
        viewport(focus: focus).visibleChunks
    }

    /// The visible chunks around `focus` and a priority for every chunk
    /// within `StreamedWorld.priorityKeepGap` of them. Records the view's
    /// motion, so call it exactly once per run step.
    public mutating func residency(focus: CellPosition) -> StreamedRun.Residency {
        let viewport = Self.viewport(focus: focus)
        let visible = viewport.visibleChunks
        let gap = StreamedWorld.priorityKeepGap
        let region = ChunkRegion(x: (visible.x.lowerBound - gap)...(visible.x.upperBound + gap),
                                 y: (visible.y.lowerBound - gap)...(visible.y.upperBound + gap))
        return (visible, tracker.update(viewport: viewport, region: region))
    }
}
