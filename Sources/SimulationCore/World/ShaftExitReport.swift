/// What the shaft exit passes of one generation did.
struct ShaftExitReport: Equatable {
    /// The pass before the structures and the arena; nil without a spawn template.
    var first: ShaftExit?
    /// The boss arena found a place only over the exit's cells.
    var arenaRetried = false
    /// The pass over the finished cave, after hazard sealing, the structures and
    /// the arena; nil without a spawn template.
    var last: ShaftExit?
    /// Every cell either pass carved.
    var cells = Set<Int>()
    /// Every cell of the ways out: those either pass carved, open before or not, and
    /// the one the last pass found open. Lava containment keeps them empty, and
    /// hazard sealing those of the first pass.
    var route = Set<Int>()
}
