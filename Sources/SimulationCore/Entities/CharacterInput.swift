/// The character's movement input for one tick: the values
/// `FixtureCharacter.advance` reads. `horizontal` is clamped to -1...1 on
/// construction; the properties are immutable, so no assignment bypasses the
/// clamp. `jump` is a one-tick press (buffered, see character.md), `heldJump`
/// the held state (levitation).
public struct CharacterInput: Equatable, Sendable {
    public let horizontal: Int
    public let jump: Bool
    public let heldJump: Bool

    public init(horizontal: Int = 0, jump: Bool = false, heldJump: Bool = false) {
        self.horizontal = min(max(horizontal, -1), 1)
        self.jump = jump
        self.heldJump = heldJump
    }
}
