/// Character fields a streamed run save checks: the saved fields against
/// their live ranges, and the unsaved id and perks against the defaults a
/// restore gives them.
public enum StreamedRunCharacterField: Equatable, Sendable {
    case grounded, verticalVelocity, verticalRemainder, landingImpactVelocity, fallStart, landedThisTick,
         landingFallDistance, levitationEnergy, perks, id
}
