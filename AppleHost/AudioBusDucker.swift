import Foundation

/// Pure, stepped gain curve that ducks the music, ambient and voice buses
/// while a loud sound plays. One `step()` is 1/60 s; the struct holds no clock
/// and no audio objects, so a sequence of calls always yields the same gains.
///
/// Each ducked bus keeps an integer depth in `0...fullDepth`: 0 is unity gain,
/// `fullDepth` is the bus's duck target. An attack step adds `releaseSteps`
/// units and a release step removes `attackSteps` units, so the target is
/// reached in exactly `attackSteps` steps and unity in exactly `releaseSteps`
/// steps, with no tolerance constant. The sfx bus is never ducked.
///
/// A music hold (`noteMusicHold(steps:)`) keeps the music bus attacking for a
/// counted number of steps, for a stinger that plays over the music; ambient
/// and voice follow the triggers only.
///
/// Mutated only on the audio queue.
struct BusDucker: Sendable, Equatable {

    /// Duck target and step counts for one bus.
    struct Profile: Sendable, Equatable {
        /// Gain at full depth, in `0...1`.
        let target: Float
        /// Steps from unity to `target`.
        let attackSteps: Int
        /// Steps from `target` back to unity.
        let releaseSteps: Int

        /// Depth units between unity and the target.
        var fullDepth: Int { attackSteps * releaseSteps }

        /// The gain at `depth`. Depth 0 is exactly 1.0 and a depth at or past
        /// `fullDepth` is exactly `target`; in between it is linear.
        func gain(depth: Int) -> Float {
            if depth <= 0 { return 1.0 }
            if depth >= fullDepth { return target }
            let fraction = Float(depth) / Float(fullDepth)
            return min(1, max(target, 1 - (1 - target) * fraction))
        }

        /// `depth` after one step toward the target (`attacking`) or toward
        /// unity, clamped to `0...fullDepth`.
        func advanced(_ depth: Int, attacking: Bool) -> Int {
            attacking ? min(fullDepth, depth + releaseSteps) : max(0, depth - attackSteps)
        }
    }

    /// A trigger keeps the buses ducking for this many steps after it.
    static let idleSteps = 30

    static let musicProfile = Profile(target: 0.2, attackSteps: 3, releaseSteps: 60)
    static let ambientProfile = Profile(target: 0.5, attackSteps: 6, releaseSteps: 120)
    static let voiceProfile = Profile(target: 0.7, attackSteps: 12, releaseSteps: 30)

    /// The duck profile of `bus`; nil for `.sfx`, which is never ducked.
    static func profile(for bus: AudioRouter.Bus) -> Profile? {
        switch bus {
        case .sfx: return nil
        case .ambient: return ambientProfile
        case .music: return musicProfile
        case .voice: return voiceProfile
        }
    }

    private var musicDepth = 0
    private var ambientDepth = 0
    private var voiceDepth = 0

    /// Steps since the last `noteTrigger()`. Nil before the first trigger.
    /// Stops counting at `idleSteps + 1`, the first age that no longer ducks.
    private(set) var age: Int?

    /// Steps the music bus still attacks for a hold, whatever the trigger age.
    private var musicHoldSteps = 0

    init() {}

    /// Marks a ducking trigger at the current step. Moves no gain; the next
    /// `step()` starts or continues the attack from the current depth.
    mutating func noteTrigger() {
        age = 0
    }

    /// Holds the music bus ducked for the next `steps` steps, replacing any
    /// hold still running. Moves no gain; the first release move comes at step
    /// `steps + 1` unless a trigger still ducks then.
    mutating func noteMusicHold(steps: Int) {
        precondition(steps > 0, "BusDucker: a music hold needs at least one step")
        musicHoldSteps = steps
    }

    /// Ends the music hold; the next `step()` releases music unless a trigger
    /// still ducks.
    mutating func endMusicHold() {
        musicHoldSteps = 0
    }

    /// Steps left in the music hold; 0 when none runs.
    var musicHoldStepsRemaining: Int { musicHoldSteps }

    /// Advances one step: each bus moves toward its target while the last
    /// trigger is at most `idleSteps` steps old, and toward unity afterwards.
    /// Music also moves toward its target while a hold has steps left.
    mutating func step() {
        let holding = musicHoldSteps > 0
        if holding { musicHoldSteps -= 1 }
        if let current = age, current <= Self.idleSteps {
            age = current + 1
        }
        let ducking = isDucking
        musicDepth = Self.musicProfile.advanced(musicDepth, attacking: ducking || holding)
        ambientDepth = Self.ambientProfile.advanced(ambientDepth, attacking: ducking)
        voiceDepth = Self.voiceProfile.advanced(voiceDepth, attacking: ducking)
    }

    /// The current gain of `bus`; 1.0 for `.sfx`.
    func gain(for bus: AudioRouter.Bus) -> Float {
        switch bus {
        case .sfx: return 1.0
        case .ambient: return Self.ambientProfile.gain(depth: ambientDepth)
        case .music: return Self.musicProfile.gain(depth: musicDepth)
        case .voice: return Self.voiceProfile.gain(depth: voiceDepth)
        }
    }

    /// True when every bus is at unity, no trigger is within `idleSteps` and
    /// no music hold has steps left.
    var isAtRest: Bool {
        musicDepth == 0 && ambientDepth == 0 && voiceDepth == 0 && !isDucking && musicHoldSteps == 0
    }

    private var isDucking: Bool {
        age.map { $0 <= Self.idleSteps } ?? false
    }
}
