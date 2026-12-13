/// Levitation master: multiplies levitation energy cap by 1.5, on top of extra
/// levitation.
public struct LevitationMasterEffect: PerkEffect {
    public static let perkType: PerkType = .levitationMaster

    public init() {}

    public func apply(to caveRun: inout CaveRun) {
        caveRun.character.perkLevitationMaster = true
    }

    public func revert(from caveRun: inout CaveRun) {
        caveRun.character.perkLevitationMaster = false
        caveRun.character.levitationEnergy = min(caveRun.character.levitationEnergy,
                                                 caveRun.character.effectiveMaxLevitationEnergy)
    }
}
