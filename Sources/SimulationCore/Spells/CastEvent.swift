/// Presentation-only cast event emitted by WandController during a tick.
///
/// Consumed by recoil (future goal) and debug HUD. Excluded from snapshot digest.
/// Follows the existing pattern of `ExplosionDamageEvent`, `BlastFlash`, and
/// `lastProjectilePaths`: presentation-only sidecar state excluded from the
/// simulation snapshot digest.
public struct CastEvent: Equatable, Sendable {
    public let wandId: Int           // index into CaveRun.wands
    public let tick: UInt64          // simulation tick when cast occurred
    public let origin: CellPosition  // character center at cast time
    public let direction: CellPosition  // normalized aim vector (cells/tick) with spread applied
    public let projectileId: UInt64  // spawned projectile ID
    public let spellId: String       // blueprint.id
    public let manaCost: UInt8       // actual cost deducted

    public init(wandId: Int,
                tick: UInt64,
                origin: CellPosition,
                direction: CellPosition,
                projectileId: UInt64,
                spellId: String,
                manaCost: UInt8) {
        self.wandId = wandId
        self.tick = tick
        self.origin = origin
        self.direction = direction
        self.projectileId = projectileId
        self.spellId = spellId
        self.manaCost = manaCost
    }
}