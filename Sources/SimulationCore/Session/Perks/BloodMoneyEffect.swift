/// Blood money: gold pickups pay half again, max health drops by
/// `CaveRun.bloodMoneyMaxHealthPenalty`.
public struct BloodMoneyEffect: PerkEffect {
    public static let perkType: PerkType = .bloodMoney

    public init() {}

    public func apply(to caveRun: inout CaveRun) {
        // No health cap here: reapply runs this before the max-health grant, so
        // a cap would lose health. selectPerk and reapplyActivePerks cap after.
        caveRun.perkMaxHealthPenalty = CaveRun.bloodMoneyMaxHealthPenalty
    }

    public func revert(from caveRun: inout CaveRun) {
        caveRun.perkMaxHealthPenalty = 0
        caveRun.healthThousandths = min(caveRun.healthThousandths, caveRun.effectiveMaxHealth * 1000)
    }
}
