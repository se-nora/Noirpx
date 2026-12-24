/// A modifier that only changes a projectile's stats. It applies to a queued
/// carrier in slot order, and to a payload from the gap before it.
public enum StatModifier: String, CaseIterable, Equatable, Sendable {
    case damagePlus = "damage_plus"
    case heavyShot = "heavy_shot"
    case speedUp = "speed_up"

    /// The blueprint with this modifier applied:
    ///   - speed_up: doubles speed, reduces a set maxRange by 2 (min 1); no range stays none.
    ///   - heavy_shot: adds +10 damageBonus, reduces speed to 3/4, adds +8 recoil.
    ///   - damage_plus: adds +5 damageBonus.
    public func apply(to blueprint: ProjectileBlueprint) -> ProjectileBlueprint {
        var copy = blueprint
        switch self {
        case .speedUp:
            // speed is UInt16; use Int math to avoid overflow, then clamp.
            copy.speed = ProjectileSpeed(min(Int(UInt16.max), Int(blueprint.speed) * 2))
            copy.maxRange = blueprint.maxRange.map { max(1, $0 - 2) }
        case .heavyShot:
            copy.damageBonus += 10
            copy.speed = ProjectileSpeed(max(1, Int(blueprint.speed) * 3 / 4))
            copy.recoil += 8
        case .damagePlus:
            copy.damageBonus += 5
        }
        return copy
    }
}
