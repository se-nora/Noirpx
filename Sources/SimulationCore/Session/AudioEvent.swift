/// Presentation-only audio event emitted by the simulation during a tick.
///
/// The host consumes these via `AudioPlayback.play(_:)` to play sounds for
/// explosions, spell casts, creature hurt/death, material contacts, ambient
/// biome beds, player hurt/death, gold pickup, flask collect/pour/throw, and
/// spell hits. Events carry cell positions and velocities for spatial
/// playback, and creature events carry the creature's `kind`, which the host
/// resolves to an asset. Events carry no platform types and no asset names —
/// they are pure data safe to emit from the fixed tick.
///
/// Follows the existing pattern of `ExplosionDamageEvent`, `BlastFlash`, and
/// `lastProjectilePaths`: presentation-only sidecar state excluded from the
/// simulation snapshot, digest, replay, and save.
public enum AudioEvent: Equatable, Hashable, Sendable {
    /// An explosion detonated at `center` with `power` on `tick`.
    /// `velocity` is `(0, 0)` — explosions are instantaneous.
    case explosion(center: CellPosition, power: Int, velocity: CellVelocity?, tick: UInt64)

    /// A spell was cast from `origin` with `spellId` on `tick`.
    /// `velocity` is the projectile's initial velocity (cells/tick).
    case spellCast(origin: CellPosition, spellId: String, velocity: CellVelocity?, tick: UInt64)

    /// A creature took `damage` at `position` on `tick`.
    /// `velocity` is the creature's current velocity (cells/tick).
    /// `kind` is the creature's species kind for per-species vocal resolution.
    case creatureHurt(creatureId: UInt64, position: CellPosition, damage: Int, velocity: CellVelocity?, kind: Creature.Kind, tick: UInt64)

    /// A creature died at `position` on `tick`.
    /// `velocity` is the creature's velocity at death (cells/tick).
    /// `kind` is the creature's species kind for per-species vocal resolution.
    case creatureDeath(creatureId: UInt64, position: CellPosition, velocity: CellVelocity?, kind: Creature.Kind, tick: UInt64)

    /// A material contact of `intensity` at `position` on `tick` (e.g. water
    /// splash, fire crackle). `secondaryMaterial` is the other material in the
    /// interaction; `nil` means self-contact (same material as primary).
    case materialContact(material: Material, secondaryMaterial: Material?, position: CellPosition, intensity: UInt8, tick: UInt64)

    /// Ambient biome bed `biome` entered on `tick` (positionless). No velocity.
    case ambientBed(biome: String, tick: UInt64)

    /// Stop the current ambient biome bed on `tick` (positionless).
    case ambientStop(tick: UInt64)

    /// The player lost `damage` hit points at `position` on `tick`, summed over
    /// the tick's non-lethal hits.
    case playerHurt(position: CellPosition, damage: Int, tick: UInt64)

    /// The player died at `position` on `tick`.
    case playerDeath(position: CellPosition, tick: UInt64)

    /// The player gained `cells` gold at `position` on `tick`, summed over the tick.
    case goldPickup(position: CellPosition, cells: Int, tick: UInt64)

    /// The flask collected `material` from the cell at `position` on `tick`.
    case flaskCollect(position: CellPosition, material: Material, tick: UInt64)

    /// The flask poured `material` into the cell at `position` on `tick`.
    case flaskPour(position: CellPosition, material: Material, tick: UInt64)

    /// The flask was thrown and shattered at `impact` on `tick`.
    case flaskThrow(impact: CellPosition, tick: UInt64)

    /// A projectile damaged a creature at `position` on `tick`.
    case spellHit(position: CellPosition, tick: UInt64)
}
