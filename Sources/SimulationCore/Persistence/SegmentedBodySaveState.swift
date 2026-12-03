/// Segmented body (worm) for serialization.
public struct SegmentedBodySaveState: Equatable, Sendable {
    public let segments: [WormSegmentSaveState]
    public let segmentContactDamage: Int

    public init(segments: [WormSegmentSaveState], segmentContactDamage: Int) {
        self.segments = segments
        self.segmentContactDamage = segmentContactDamage
    }
}
