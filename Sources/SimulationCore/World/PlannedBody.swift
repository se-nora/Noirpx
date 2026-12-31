/// Size of the character body generated places must have room for. The playable
/// body (`FixtureCharacter`) is still smaller; placement and carving that leave
/// room for a body use this one, so the world does not change when she grows.
enum PlannedBody {
    static let width = 7
    static let height = 16
}
