/// Presentation-only audio event emitted by the simulation during a tick.
///
/// The host consumes these via `AudioPlayback.play(_:)` to play sounds for
/// explosions, spell casts, creature hurt/death, material contacts, and
/// ambient biome beds. Events carry no platform types, no asset references,
/// and no spatial data — they are pure data safe to emit from the fixed tick.
///
/// Follows the existing pattern of `ExplosionDamageEvent`, `BlastFlash`, and
/// `lastProjectilePaths`: presentation-only sidecar state excluded from the
/// simulation snapshot digest.
public enum AudioEvent: Equatable, Hashable, Sendable {
    /// An explosion detonated at `center` with `power` on `tick`.
    case explosion(center: CellPosition, power: Int, tick: UInt64)

    /// A spell was cast from `origin` with `spellId` on `tick`.
    case spellCast(origin: CellPosition, spellId: String, tick: UInt64)

    /// A creature took `damage` at `position` on `tick`.
    case creatureHurt(creatureId: UInt64, position: CellPosition, damage: Int, tick: UInt64)

    /// A creature died at `position` on `tick`.
    case creatureDeath(creatureId: UInt64, position: CellPosition, tick: UInt64)

    /// A material contact of `intensity` at `position` on `tick` (e.g. water
    /// splash, fire crackle).
    case materialContact(material: Material, position: CellPosition, intensity: UInt8, tick: UInt64)

    /// Ambient biome bed `biome` entered on `tick` (positionless).
    case ambientBed(biome: String, tick: UInt64)
}
