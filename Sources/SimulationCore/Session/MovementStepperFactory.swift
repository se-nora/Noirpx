/// Resolves the stepper for a species catalog entry, configured with its
/// body dimensions so support checks are exact per species.
public struct MovementStepperFactory {
    public static func stepper(for species: CreatureSpecies) -> any CreatureMovementStepper {
        switch species.movementMode {
        case .ground:
            return GroundWalkerStepper(width: species.width, height: species.height)
        case .hopper:
            return HopperStepper(width: species.width, height: species.height,
                                 hopInterval: species.moveInterval)
        case .flyer, .swimmer, .climber:
            // Modes deferred to follow-up goals fall back to ground semantics
            // so the creature remains supported instead of silently dying.
            return GroundWalkerStepper(width: species.width, height: species.height)
        case .burrower:
            return BurrowerStepper(digPower: species.digPower)
        }
    }
}