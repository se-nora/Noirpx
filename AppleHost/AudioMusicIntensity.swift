import Foundation

/// Pure, stepped gain curve of the second music layer. One `step()` is 1/60 s;
/// the struct holds no clock and no audio objects, so a sequence of calls
/// always yields the same gains.
///
/// Gain and target are integers in `0...fullUnits` (like `BusDucker`'s depths),
/// so 0, 0.5 and 1 are reached exactly with no tolerance constant. `add(_:)`
/// raises the target and restarts the hold; the gain rises toward the target in
/// 0.5 s, the target holds for 3 s after the last add, then falls to zero over
/// up to 10 s with the gain following it.
///
/// Mutated only on the audio queue.
struct MusicIntensity: Sendable, Equatable {

    /// Units at gain 1.0.
    static let fullUnits = 600
    /// Units the gain moves toward the target per step: 0 to 1 in 30 steps.
    static let riseUnitsPerStep = 20
    /// Units the target falls per step once the hold is over: 1 to 0 in 600 steps.
    static let fallUnitsPerStep = 1
    /// Steps the target holds after the last `add(_:)`.
    static let holdSteps = 180

    private(set) var gainUnits = 0
    private(set) var targetUnits = 0

    /// Steps since the last `add(_:)`. Nil before the first. Stops counting at
    /// `holdSteps + 1`, the first age that no longer holds.
    private(set) var stepsSinceAdd: Int?

    init() {}

    /// Raises the target by `amount` (a gain in `0...1`; larger values count as
    /// 1) up to full and restarts the hold. Moves no gain; the next `step()`
    /// starts or continues the rise. Zero changes nothing.
    mutating func add(_ amount: Float) {
        precondition(amount.isFinite && amount >= 0, "music intensity amount must be finite and non-negative")
        if amount == 0 { return }
        let units = Int((min(amount, 1) * Float(Self.fullUnits)).rounded())
        targetUnits = min(Self.fullUnits, targetUnits + units)
        stepsSinceAdd = 0
    }

    /// Advances one step: ages the hold, lowers the target once the hold is
    /// over, then moves the gain toward the target.
    mutating func step() {
        if let age = stepsSinceAdd, age <= Self.holdSteps {
            stepsSinceAdd = age + 1
        }
        if !isHolding {
            targetUnits = max(0, targetUnits - Self.fallUnitsPerStep)
        }
        if gainUnits < targetUnits {
            gainUnits = min(targetUnits, gainUnits + Self.riseUnitsPerStep)
        } else {
            gainUnits = max(targetUnits, gainUnits - Self.riseUnitsPerStep)
        }
    }

    /// The layer's gain in `0...1`.
    var gain: Float { Float(gainUnits) / Float(Self.fullUnits) }

    /// True when the gain and the target are both zero.
    var isAtRest: Bool { gainUnits == 0 && targetUnits == 0 }

    private var isHolding: Bool {
        stepsSinceAdd.map { $0 <= Self.holdSteps } ?? false
    }
}
