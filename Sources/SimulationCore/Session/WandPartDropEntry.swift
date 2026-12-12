/// One independently rolled part chance: a part type, the weights of the tiers
/// it can come out as, and the odds that it drops at all.
public struct WandPartDropEntry: Equatable, Sendable {
    /// The part type this entry drops.
    public let partType: WandPartType
    /// Tier to weight. Read in sorted tier order only, never in dictionary order.
    public let tierWeights: [UInt8: Int]
    /// Odds of dropping, `0...1`; clamped when rolled, and a non-finite value never drops.
    public let dropChance: Double

    public init(partType: WandPartType, tierWeights: [UInt8: Int], dropChance: Double) {
        self.partType = partType
        self.tierWeights = tierWeights
        self.dropChance = dropChance
    }

    /// Common 70, rare 25, legendary 5.
    public static let standardTierWeights: [UInt8: Int] = [0: 70, 1: 25, 2: 5]
}
