/// Origin of a status application.
public enum StatusSource: UInt8, Sendable {
    case materialFire
    case materialLava
    case materialAcid
    case materialWater
    case materialIce
    case projectile
    case explosion
    case contact
    case spell
}