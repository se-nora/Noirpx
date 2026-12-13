/// Max health: adds `CaveRun.maxHealthPerkBonus` hit points to max health. Heal is
/// applied once on selection via selectPerk; apply/revert only manage the bonus and cap.
public struct MaxHealthEffect: PerkEffect {
    public static let perkType: PerkType = .maxHealth

    public init() {}

    public func apply(to caveRun: inout CaveRun) {
        // Set the absolute bonus (can only select once per run).
        // Do NOT heal here - heal is done in selectPerk on first selection.
        caveRun.perkMaxHealthGrant = CaveRun.maxHealthPerkBonus
        caveRun.healthThousandths = min(caveRun.healthThousandths, caveRun.effectiveMaxHealth * 1000)
    }

    public func revert(from caveRun: inout CaveRun) {
        caveRun.perkMaxHealthGrant = 0
        caveRun.healthThousandths = min(caveRun.healthThousandths, caveRun.effectiveMaxHealth * 1000)
    }
}