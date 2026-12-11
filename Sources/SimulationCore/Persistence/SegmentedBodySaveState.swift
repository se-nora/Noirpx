/// Segmented body (worm) for serialization.
public struct SegmentedBodySaveState: Equatable, Sendable {
    public let segments: [WormSegmentSaveState]

    public init(segments: [WormSegmentSaveState]) {
        self.segments = segments
    }
}
