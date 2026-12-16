/// Why `WandAssembly.plan` or `CaveRun.assembleWand` changed nothing.
public enum WandAssemblyRefusal: Error, Equatable, Sendable {
    /// The run is not in a sanctuary.
    case notInSanctuary
    /// The run holds no wand.
    case noActiveWand
    /// No carried part has this id (including an empty id).
    case unknownPart(id: String)
    /// The part with this id fills another slot than the one it was chosen for.
    case wrongPartType(id: String, expected: WandPartType, actual: WandPartType)
    /// The current wand holds more spells than the assembled wand has slots.
    case spellOverflow(spells: Int, capacity: Int)
}
