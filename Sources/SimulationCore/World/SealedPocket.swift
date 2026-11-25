/// A sealed pocket: small enclosed cavity requiring digging.
/// Contains a high-value reward inside solid walls.
public struct SealedPocket: Equatable, Sendable {
    /// Pocket center.
    public let center: CellPosition
    /// Solid wall cells forming the enclosure.
    public let wallCells: Set<Int>
    /// Interior empty/reward cells (accessible only by digging).
    public let interiorCells: Set<Int>
    /// Reward material inside the pocket.
    public let rewardMaterial: Material
}