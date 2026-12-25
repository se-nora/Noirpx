/// What the character did in one tick, as `WitchMotion.advance` reads it.
public struct WitchMotionInput: Equatable, Sendable {
    /// Cells moved across the tick, y up.
    public var dx: Int
    public var dy: Int
    public var groundedBefore: Bool
    public var groundedAfter: Bool
    /// The sign of the vertical velocity after the tick; `dy` is 0 on some
    /// airborne ticks.
    public var verticalDirection: Int
    public var isLevitating: Bool
    /// Nil keeps the current facing.
    public var facing: RagdollFacing?
    /// The impact speed of a landing on this tick, 0 when she did not land.
    public var landingImpact: Int

    public init(dx: Int, dy: Int, groundedBefore: Bool, groundedAfter: Bool, verticalDirection: Int,
                isLevitating: Bool, facing: RagdollFacing?, landingImpact: Int) {
        self.dx = dx
        self.dy = dy
        self.groundedBefore = groundedBefore
        self.groundedAfter = groundedAfter
        self.verticalDirection = verticalDirection
        self.isLevitating = isLevitating
        self.facing = facing
        self.landingImpact = landingImpact
    }

    /// The input for one `FixtureCharacter.advance` from `before` to `after`.
    /// `horizontal` is the value passed to that call, not the key held: a status
    /// that blocks movement passes 0.
    public init(before: FixtureCharacter, after: FixtureCharacter, horizontal: Int) {
        let facing: RagdollFacing? = horizontal == 0 ? nil : (horizontal > 0 ? .right : .left)
        self.init(dx: after.position.x - before.position.x,
                  dy: after.position.y - before.position.y,
                  groundedBefore: before.grounded,
                  groundedAfter: after.grounded,
                  verticalDirection: after.verticalVelocity.signum(),
                  isLevitating: after.levitationEnergy < before.levitationEnergy,
                  facing: facing,
                  landingImpact: after.landedThisTick ? after.lastLandingImpactVelocity : 0)
    }

    /// The cells she stepped up by walking. She may have landed on the same tick.
    public var stepUpCells: Int {
        groundedAfter && dx != 0 && (1...FixtureCharacter.maximumStepHeight).contains(dy) ? dy : 0
    }
}
