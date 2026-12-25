/// When a held or tapped cast button starts and stops the wand.
public enum HeldCastRule {
    /// Whether a cast should be attempted this tick: cast is held or was
    /// pressed since the last tick, no cast sequence is running, and the
    /// player's statuses do not block attack. A press dropped while blocked is
    /// not buffered; a held cast fires on the first unblocked tick.
    public static func shouldAttempt(castHeld: Bool, castPressed: Bool, isCasting: Bool,
                                     attackBlocked: Bool = false) -> Bool {
        (castHeld || castPressed) && !isCasting && !attackBlocked
    }

    /// Whether the running cast sequence should be stopped this tick: the
    /// button is no longer held.
    public static func shouldStop(castHeld: Bool, isCasting: Bool) -> Bool {
        !castHeld && isCasting
    }
}
