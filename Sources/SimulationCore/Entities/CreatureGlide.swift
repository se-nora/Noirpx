/// Spreads the whole-cell steps of a creature over the ticks between them.
///
/// A creature jumps ahead once per `moveInterval` ticks, by a cell or, over a
/// ledge, by up to its width, and keeps the jump in `velocity`. Drawing it back
/// by the part of that step it has not had time to cover makes the figure arrive
/// just when the next step is due.
enum CreatureGlide {
    /// Q8 offset, in world directions, from where the creature stands to where
    /// its figure is. Never more than its last step.
    static func shift(of creature: Creature, manner: CreatureManner) -> FixedPoint {
        let interval = manner.moveInterval
        let age = creature.phase % interval
        guard interval > 1, !creature.statuses.movementBlocked,
              isLastStepUnderway(creature, manner, age: age) else { return .zero }
        let remaining = interval - age
        return FixedPoint(x: Int32(-256 * Int(creature.velocity.x) * remaining / interval),
                          y: Int32(-256 * Int(creature.velocity.y) * remaining / interval))
    }

    /// Whether `velocity` is the step of the running interval. A creature that
    /// rests keeps its last velocity, which must not be shown a second time, so
    /// the ticks since the state began decide on which side of it the step fell.
    private static func isLastStepUnderway(_ creature: Creature, _ manner: CreatureManner, age: Int) -> Bool {
        switch creature.state {
        case .idle, .windingUp:
            // Neither state moves: only a step from before it can be unfinished.
            return age > creature.stateTicks
        case .wander:
            // Rest turns the creature around, so a step against its direction is old.
            return age <= creature.stateTicks || Int(creature.velocity.x) * creature.direction > 0
        case .chase:
            guard manner.attackCooldown > 0, creature.attackCooldownRemaining > 0 else { return true }
            let sinceAttack = manner.attackCooldown - creature.attackCooldownRemaining
            return age <= sinceAttack || age > sinceAttack + creature.windUpLength
        case .fleeing:
            return true
        case .attack:
            return manner.isCaster
        case .dead:
            return false
        }
    }
}
