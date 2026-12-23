/// One craftable wand component: a type, a quality tier, its stat deltas,
/// behavior flags, and a stable id that seeds its per-part variance.
public struct WandPart: Equatable, Sendable {
    /// Which wand slot this part fills.
    public let partType: WandPartType
    /// Quality tier, always `0...WandPartStats.maximumTier`.
    public let tier: UInt8
    /// Stat adjustments before variance.
    public let statDeltas: WandStatDeltas
    /// Special-behavior bits the composed wand carries (`WandPartFlags`).
    public let flags: WandPartFlags
    /// Stable identifier; also the variance seed input (equal ids vary equally).
    public let partId: String

    /// Builds a part with explicit deltas. `tier` is clamped to
    /// `0...WandPartStats.maximumTier`; `statDeltas` are kept verbatim.
    public init(partType: WandPartType,
                tier: UInt8,
                statDeltas: WandStatDeltas,
                flags: WandPartFlags,
                partId: String) {
        self.partType = partType
        self.tier = WandPartStats.clampedTier(tier)
        self.statDeltas = statDeltas
        self.flags = flags
        self.partId = partId
    }

    /// Builds a part whose deltas come from the tier table
    /// (`WandPartStats.deltas(for:tier:)`). `tier` is clamped first.
    public init(partType: WandPartType,
                tier: UInt8,
                partId: String,
                flags: WandPartFlags = []) {
        let clamped = WandPartStats.clampedTier(tier)
        self.init(partType: partType,
                  tier: clamped,
                  statDeltas: WandPartStats.deltas(for: partType, tier: clamped),
                  flags: flags,
                  partId: partId)
    }

    /// Plain-value mirror of a part, as run saves and a wand's record hold it.
    /// Holds the raw fields; nothing is clamped or validated here.
    public struct SaveState: Equatable, Sendable {
        public let partType: WandPartType
        public let tier: UInt8
        public let statDeltas: WandStatDeltas
        public let flags: WandPartFlags
        public let partId: String

        public init(partType: WandPartType,
                    tier: UInt8,
                    statDeltas: WandStatDeltas,
                    flags: WandPartFlags,
                    partId: String) {
            self.partType = partType
            self.tier = tier
            self.statDeltas = statDeltas
            self.flags = flags
            self.partId = partId
        }
    }

    /// The part's fields as a `SaveState`.
    public var saveState: SaveState {
        SaveState(partType: partType, tier: tier, statDeltas: statDeltas, flags: flags, partId: partId)
    }

    /// Restores a part from a `SaveState`: tier is clamped, deltas are verbatim.
    public init(saveState: SaveState) {
        self.init(partType: saveState.partType,
                  tier: saveState.tier,
                  statDeltas: saveState.statDeltas,
                  flags: saveState.flags,
                  partId: saveState.partId)
    }
}
