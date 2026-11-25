/// One entry in a biome's creature roster: which kinds may spawn, their
/// per-run budget, depth scaling, and spawn-rule constraints.
public struct CreatureRosterEntry: Equatable, Sendable {
    /// The creature kind this entry governs.
    public let kind: Creature.Kind
    /// Maximum spawns of this kind per run (before the global entity cap).
    public let countBudget: Int
    /// Multiplier applied per biome band depth (1.0 = uniform).
    public let depthScaling: Double
    /// Spawn rules that restrict placement (e.g., "validFloor", "nearLava", "inSlime", "onCeiling").
    public let spawnRules: [String]

    public init(kind: Creature.Kind, countBudget: Int, depthScaling: Double = 1.0, spawnRules: [String] = ["validFloor"]) {
        precondition(countBudget >= 0, "countBudget must be >= 0")
        precondition(depthScaling > 0, "depthScaling must be > 0")
        self.kind = kind
        self.countBudget = countBudget
        self.depthScaling = depthScaling
        self.spawnRules = spawnRules
    }
}