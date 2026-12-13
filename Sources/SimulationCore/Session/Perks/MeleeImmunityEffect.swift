/// Melee immunity: creature bites deal no damage. The bite rule reads
/// `activePerks`, so there is no stat to apply or revert.
public struct MeleeImmunityEffect: PerkEffect {
    public static let perkType: PerkType = .meleeImmunity

    public init() {}

    public func apply(to caveRun: inout CaveRun) {}

    public func revert(from caveRun: inout CaveRun) {}
}
