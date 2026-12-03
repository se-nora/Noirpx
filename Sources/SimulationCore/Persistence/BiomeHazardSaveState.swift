/// Biome hazard state for serialization.
public struct BiomeHazardSaveState: Equatable, Sendable {
    public let id: UInt64
    public let kind: BiomeHazard.Kind
    public let position: CellPosition
    public let size: CellPosition
    public let fallSpeed: Int
    public let landed: Bool
    public let stepAccumulator: Int
    public let damage: Int

    public init(
        id: UInt64,
        kind: BiomeHazard.Kind,
        position: CellPosition,
        size: CellPosition,
        fallSpeed: Int,
        landed: Bool,
        stepAccumulator: Int,
        damage: Int
    ) {
        self.id = id
        self.kind = kind
        self.position = position
        self.size = size
        self.fallSpeed = fallSpeed
        self.landed = landed
        self.stepAccumulator = stepAccumulator
        self.damage = damage
    }
}
