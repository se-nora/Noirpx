/// Quick hands: wand recharge is a quarter shorter. The wand controller reads
/// `CaveRun.wandPerkValues`, so there is no stat to apply or revert.
public struct QuickHandsEffect: PerkEffect {
    public static let perkType: PerkType = .quickHands

    public init() {}

    public func apply(to caveRun: inout CaveRun) {}

    public func revert(from caveRun: inout CaveRun) {}
}
