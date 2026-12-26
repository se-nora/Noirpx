import Foundation

/// Pure, stepped envelope, level and pan of the one fire crackle loop. One
/// `step()` is 1/60 s; the struct holds no clock and no audio objects, so a
/// sequence of calls always yields the same gains.
///
/// A fire contact holds the loop for `holdSteps` steps and sets the level and
/// pan to move toward. The envelope climbs to full over `fadeSteps` and falls
/// back over `fadeSteps` once the hold ends, so the loop is finished
/// `holdSteps + fadeSteps` steps after the last contact.
///
/// A burning bucket may wait 30 simulation ticks between events, so `holdSteps`
/// host steps bridge that wait down to one third of full simulation speed;
/// below that the loop may stop and start again.
///
/// Mutated only on the audio queue.
struct FireLoopLevel: Sendable, Equatable {
    /// A contact holds the loop up for this many steps after it.
    static let holdSteps = 90
    /// Steps from silence to the full envelope, and back.
    static let fadeSteps = 30
    /// Largest change of `level` in one step.
    static let maxLevelStep: Float = 1.0 / 120
    /// Largest change of `pan` in one step.
    static let maxPanStep: Float = 1.0 / 60

    private(set) var holdRemaining = FireLoopLevel.holdSteps
    private(set) var envelope = 0
    private(set) var level: Float
    private(set) var pan: Float
    private var targetLevel: Float
    private var targetPan: Float

    init(level: Float, pan: Float) {
        self.level = level
        self.pan = pan
        targetLevel = level
        targetPan = pan
    }

    var gain: Float { level * Float(envelope) / Float(Self.fadeSteps) }

    var isFinished: Bool { holdRemaining == 0 && envelope == 0 }

    /// Restarts the hold and aims at the contact's level and pan. A fading
    /// envelope climbs again from where it is.
    mutating func noteContact(level: Float, pan: Float) {
        holdRemaining = Self.holdSteps
        targetLevel = level
        targetPan = pan
    }

    mutating func step() {
        if holdRemaining > 0 {
            holdRemaining -= 1
            envelope = min(Self.fadeSteps, envelope + 1)
        } else {
            envelope = max(0, envelope - 1)
        }
        level = Self.moved(level, toward: targetLevel, by: Self.maxLevelStep)
        pan = Self.moved(pan, toward: targetPan, by: Self.maxPanStep)
    }

    private static func moved(_ value: Float, toward target: Float, by maxStep: Float) -> Float {
        let difference = target - value
        if abs(difference) <= maxStep { return target }
        return value + (difference > 0 ? maxStep : -maxStep)
    }
}
