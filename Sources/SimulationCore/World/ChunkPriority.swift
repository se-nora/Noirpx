/// How urgently a chunk needs simulation, from most to least urgent.
public enum ChunkPriority: Equatable, Sendable {
    /// On screen or bordering it.
    case critical
    /// Close enough to come on screen soon.
    case high
    /// Far away, but the camera may be approaching it.
    case low
    /// Far away and not being approached.
    case frozen
}
