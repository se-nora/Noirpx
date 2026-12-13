/// Spell efficiency: spells cost a quarter less mana. The wand controller reads
/// `CaveRun.wandPerkValues`, so there is no stat to apply or revert.
public struct SpellEfficiencyEffect: PerkEffect {
    public static let perkType: PerkType = .spellEfficiency

    public init() {}

    public func apply(to caveRun: inout CaveRun) {}

    public func revert(from caveRun: inout CaveRun) {}
}
