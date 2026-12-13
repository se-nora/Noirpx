/// Glass cannon: the player's projectiles hit creatures twice and the player
/// takes half again as much damage. Both rules read `activePerks`, so there is
/// no stat to apply or revert.
public struct GlassCannonEffect: PerkEffect {
    public static let perkType: PerkType = .glassCannon

    public init() {}

    public func apply(to caveRun: inout CaveRun) {}

    public func revert(from caveRun: inout CaveRun) {}
}
