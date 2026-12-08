/// `craftAnywhere` changes no stat: `CraftingGating` reads the perk itself.
public struct CraftAnywhereEffect: PerkEffect {
    public static let perkType: PerkType = .craftAnywhere

    public init() {}

    public func apply(to caveRun: inout CaveRun) {}

    public func revert(from caveRun: inout CaveRun) {}
}
