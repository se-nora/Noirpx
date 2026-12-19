/// The jump presses a character has seen in its last `windowTicks` ticks and has
/// not yet used. A press made slightly before the character is grounded stays
/// available, so it still jumps on the tick the character lands.
///
/// One tick is one `FixtureCharacter.advance` call. A press made on tick `P` is
/// available on ticks `P` through `P + windowTicks - 1` and used at most once.
/// The buffer is simulation state: it has no clock and never reads input devices.
struct JumpInputBuffer: Equatable, Sendable {
    /// Ticks a press stays available, counting the tick it was made on.
    static let windowTicks = 5

    /// Bit `k` set means a press was recorded `k` ticks ago (bit 0: this tick).
    private var presses: UInt8 = 0

    /// True when no press is waiting.
    var isEmpty: Bool { presses == 0 }

    /// Starts a tick: ages every waiting press by one tick, drops those that
    /// leave the window, and stores this tick's press.
    mutating func record(_ pressed: Bool) {
        presses = ((presses << 1) & ((1 << UInt8(Self.windowTicks)) - 1)) | (pressed ? 1 : 0)
    }

    /// Uses the oldest waiting press. Returns false when none is waiting.
    mutating func consumeOldest() -> Bool {
        guard presses != 0 else { return false }
        let oldest = UInt8.bitWidth - 1 - presses.leadingZeroBitCount
        presses &= ~(1 << UInt8(oldest))
        return true
    }

    /// Drops every waiting press.
    mutating func clear() {
        presses = 0
    }
}
