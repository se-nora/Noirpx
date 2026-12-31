/// A material conversion caused by temperature, reported by a resolved action or
/// by the heat exchange pass.
public enum PhaseChangeKind: String, CaseIterable, Sendable {
    /// Ice or permafrost to water. A fire or lava cell that is used up by paying
    /// for it is not counted.
    case melted
    /// Water to ice.
    case frozen
    /// Water to steam by heat it took in through the heat exchange pass.
    case boiled
    /// Steam to water.
    case condensed
    /// Lava to stone, without water.
    case hardened
    /// Water to steam at contact with lava, fire or a hot flammable cell. Lava
    /// that hardens on the same turn counts here only.
    case quenched
}
