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
    /// `velocity` is `(0, 0)` — explosions are instantaneous.
    case explosion(center: CellPosition, power: Int, velocity: CellVelocity?, tick: UInt64)

    /// A spell was cast from `origin` with `spellId` on `tick`.
    /// `velocity` is the projectile's initial velocity (cells/tick).
    case spellCast(origin: CellPosition, spellId: String, velocity: CellVelocity?, tick: UInt64)

    /// A creature took `damage` at `position` on `tick`.
    /// `velocity` is the creature's current velocity (cells/tick).
    case creatureHurt(creatureId: UInt64, position: CellPosition, damage: Int, velocity: CellVelocity?, tick: UInt64)

    /// A creature died at `position` on `tick`.
    /// `velocity` is the creature's velocity at death (cells/tick).
    case creatureDeath(creatureId: UInt64, position: CellPosition, velocity: CellVelocity?, tick: UInt64)

    /// A material contact of `intensity` at `position` on `tick` (e.g. water
    /// splash, fire crackle). `secondaryMaterial` is the other material in the
    /// interaction; `nil` means self-contact (same material as primary).
    case materialContact(material: Material, secondaryMaterial: Material?, position: CellPosition, intensity: UInt8, tick: UInt64)

    /// Ambient biome bed `biome` entered on `tick` (positionless). No velocity.
    case ambientBed(biome: String, tick: UInt64)

    /// Stop the current ambient biome bed on `tick` (positionless).
    case ambientStop(tick: UInt64)
}
