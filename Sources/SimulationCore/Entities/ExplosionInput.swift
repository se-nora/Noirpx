/// Input for a deterministic explosion.
public struct ExplosionInput: Equatable, Sendable {
    /// Cell the explosion is reported at: damage, audio, flash and rigid-body
    /// impulse use it.
    public let center: CellPosition
    public let radius: Int
    public let power: Int
    /// Cell the blast spreads from through the grid: disk, falloff, shadowing,
    /// debris velocity and neighbour heating are measured from it. Equal to
    /// `center` unless the explosion was set off inside an indestructible cell
    /// (a projectile hitting a wall), where it is the cell in front of it.
    public let blastOrigin: CellPosition
    /// Who set the blast off: the shooter of the projectile or the creature
    /// that burst. Creature blasts spare creatures that are not hostile to
    /// it unless the run turns on creature friendly fire.
    public let owner: ProjectileOwner

    public init(center: CellPosition, radius: Int, power: Int, blastOrigin: CellPosition? = nil,
                owner: ProjectileOwner = .world) {
        precondition(radius >= 0, "Explosion radius must be non-negative")
        precondition(power >= 0, "Explosion power must be non-negative")
        self.center = center
        self.radius = radius
        self.power = power
        self.blastOrigin = blastOrigin ?? center
        self.owner = owner
    }
}