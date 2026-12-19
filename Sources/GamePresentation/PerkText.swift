import SimulationCore

/// The words the HUD uses for a perk: a short name and one line saying what it
/// does, including a downside the perk carries.
enum PerkText {
    /// Glyphs a name keeps at most.
    static let maximumNameGlyphs = 18
    /// Glyphs an effect keeps at most, so it fits a perk row untruncated.
    static let maximumEffectGlyphs = 28

    static func name(_ perk: PerkType) -> String {
        words(perk).name
    }

    static func effect(_ perk: PerkType) -> String {
        words(perk).effect
    }

    private static func words(_ perk: PerkType) -> (name: String, effect: String) {
        switch perk {
        case .fireImmunity: return ("Fire Immunity", "No fire, lava or acid damage")
        case .extraLevitation: return ("Extra Levitation", "Levitate 50% longer")
        case .maxHealth: return ("Max Health", "More max health, heals now")
        case .fasterManaRegen: return ("Mana Regen", "Wand mana regen 50% faster")
        case .explosionImmunity: return ("Blast Immunity", "No explosion damage")
        case .goldMagnet: return ("Gold Magnet", "Pulls gold from twice as far")
        case .craftAnywhere: return ("Craft Anywhere", "Craft outside the sanctuary")
        case .meleeImmunity: return ("Bite Immunity", "Bites deal no damage")
        case .spellEfficiency: return ("Spell Efficiency", "Spells cost 25% less mana")
        case .quickHands: return ("Quick Hands", "Wand recharge 25% shorter")
        case .levitationMaster: return ("Levitation Master", "Levitate 50% longer again")
        case .bloodMoney: return ("Blood Money", "Gold +50%, less max health")
        case .glassCannon: return ("Glass Cannon", "Hits twice, take 50% more")
        }
    }
}
