/// What the run's perks change about wand casting. Derived from
/// `CaveRun.activePerks`; the owner of a `WandController` sets it, and it is
/// not part of the saved wand state.
public struct WandPerkValues: Equatable, Sendable {
    public var spellEfficiency: Bool
    public var quickHands: Bool

    public static let none = WandPerkValues(spellEfficiency: false, quickHands: false)

    public init(spellEfficiency: Bool, quickHands: Bool) {
        self.spellEfficiency = spellEfficiency
        self.quickHands = quickHands
    }

    /// The wand values the given perks grant.
    public init(activePerks: Set<PerkType>) {
        self.init(spellEfficiency: activePerks.contains(.spellEfficiency),
                  quickHands: activePerks.contains(.quickHands))
    }

    /// Mana one spell costs: a quarter less with spell efficiency, rounded up.
    public func manaCost(_ cost: UInt8) -> UInt8 {
        spellEfficiency ? cost - cost / 4 : cost
    }

    /// Ticks a wand recharges: a quarter less with quick hands, rounded up.
    public func rechargeTicks(_ ticks: Int) -> Int {
        quickHands && ticks > 0 ? ticks - ticks / 4 : ticks
    }
}
