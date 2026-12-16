/// The outcome of a valid wand assembly, before it is applied to a run.
public struct WandAssemblyPlan: Equatable, Sendable {
    /// The assembled wand with perks applied and the current wand's spells moved in.
    public let wand: Wand
    /// The composer's mana regen before perks.
    public let baseManaRegen: UInt8
    /// Ids of the parts used up, in the order core, grip, emitter.
    public let consumedPartIds: [String]
}
