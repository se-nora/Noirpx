import SimulationCore

// The host module's `SnapshotBundle` is the other dependency, as for
// `MusicBundleInput(_ bundle:)` in MusicDirector.swift.

/// A run moment that plays a stinger. The raw value is the stinger's catalog key.
enum MusicMoment: String, CaseIterable, Sendable {
    case runStart = "sting/run_start"
    case levelComplete = "sting/level_complete"
    case perkTaken = "sting/perk_taken"
    case newBest = "sting/new_best"
    case death = "sting/death"
}

/// The fields of an accepted run frame that decide its moment, plus the death
/// screen and the session best depth around it.
struct MusicMomentFrame: Equatable, Sendable {
    var level: Int
    var perkCount: Int
    var inSanctuary: Bool
    var isStreamed: Bool
    var isSandbox: Bool
    /// True while the host shows the death screen.
    var showsDeathScreen: Bool
    /// The session best depth before this frame's run outcome was handled.
    var bestDepthBefore: Int
    /// The session best depth after this frame's run outcome was handled.
    var bestDepthAfter: Int

    init(level: Int, perkCount: Int, inSanctuary: Bool, isStreamed: Bool,
         isSandbox: Bool, showsDeathScreen: Bool, bestDepthBefore: Int, bestDepthAfter: Int) {
        self.level = level
        self.perkCount = perkCount
        self.inSanctuary = inSanctuary
        self.isStreamed = isStreamed
        self.isSandbox = isSandbox
        self.showsDeathScreen = showsDeathScreen
        self.bestDepthBefore = bestDepthBefore
        self.bestDepthAfter = bestDepthAfter
    }

    init(_ bundle: SnapshotBundle, showsDeathScreen: Bool, bestDepthBefore: Int, bestDepthAfter: Int) {
        var inSanctuary = false
        if case .inSanctuary = bundle.sanctuaryState { inSanctuary = true }
        self.init(level: bundle.level,
                  perkCount: bundle.activePerks.count, inSanctuary: inSanctuary,
                  isStreamed: bundle.residentChunks != nil, isSandbox: bundle.sandbox != nil,
                  showsDeathScreen: showsDeathScreen, bestDepthBefore: bestDepthBefore,
                  bestDepthAfter: bestDepthAfter)
    }
}

/// Finds the moments that play a stinger by comparing each accepted run frame
/// with the previous one. Holds only that previous frame and a baseline mark;
/// the host resets it when it starts a run.
struct MusicMomentDetector {
    private var previous: MusicMomentFrame?
    private var nextFrameIsBaseline = false

    /// Takes the next accepted run frame and returns the moment it starts. The
    /// frame becomes the previous frame whether or not it plays anything.
    mutating func observe(_ frame: MusicMomentFrame) -> MusicMoment? {
        let before = previous
        defer { previous = frame }
        if nextFrameIsBaseline {
            nextFrameIsBaseline = false
            return nil
        }
        if frame.isStreamed || frame.isSandbox { return nil }
        return Self.moment(previous: before, current: frame)
    }

    /// Forgets the previous frame and any baseline mark: the next frame is
    /// compared with nothing.
    mutating func reset() {
        previous = nil
        nextFrameIsBaseline = false
    }

    /// Makes the next observed frame a silent baseline: it plays nothing and
    /// only becomes the previous frame.
    mutating func markNextFrameAsBaseline() {
        nextFrameIsBaseline = true
    }

    /// The moment `current` starts after `previous`. One frame plays at most
    /// one, the first that matches in this priority order: death (new best
    /// instead when the session best depth was above zero and rose), run start
    /// (no previous frame: the host forgot it at a run start or the title; at
    /// level 1 outside the sanctuary), level complete, perk taken. Run start
    /// and level complete never compete: one needs no previous frame, the
    /// other one.
    static func moment(previous: MusicMomentFrame?, current: MusicMomentFrame) -> MusicMoment? {
        if current.showsDeathScreen && !(previous?.showsDeathScreen ?? false) {
            let isNewBest = current.bestDepthBefore > 0 && current.bestDepthAfter > current.bestDepthBefore
            return isNewBest ? .newBest : .death
        }
        // A sanctuary frame never starts a run.
        if previous == nil, current.level == 1, !current.inSanctuary {
            return .runStart
        }
        guard let previous else { return nil }
        if current.level > previous.level { return .levelComplete }
        if current.perkCount > previous.perkCount { return .perkTaken }
        return nil
    }
}
