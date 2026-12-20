/// Wand rules a streamed run save checks (`StreamedRunSaveLimits`): the
/// wand's shape and stats, each slot's layout, blueprint id and cooldown, the
/// saved mana, and (encoding) a mana pool and perks a restore rebuilds.
public enum StreamedRunWandField: String, CaseIterable, Equatable, Sendable {
    case capacity, slotCount, activeSlot, stats, slotFlag, blueprintId, reservedByte, modifierFlag, cooldown,
         manaCurrent, manaPool, perks
}
