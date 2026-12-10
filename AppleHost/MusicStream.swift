import AVFoundation

/// The looped part of a music file, in file frames.
struct MusicLoopRegion: Equatable, Sendable {
    let startFrame: AVAudioFramePosition
    let frameCount: AVAudioFrameCount
}

/// The music `AudioEngine.setMusicCue(_:)` should be playing. `key` is the one
/// identity of a cue.
struct MusicCue: Equatable, Sendable {
    static let silenceKey = "silence"
    static let silence = MusicCue(key: silenceKey, baseAsset: nil, layerAsset: nil)

    /// Source key of the base track, e.g. "biome/coal/explore_b", or "silence".
    let key: String
    /// Nil only for silence.
    let baseAsset: String?
    let layerAsset: String?
}

/// Loops one region of an open file on a player node, keeping two segments
/// queued so the loop is gapless. The caller owns the node's attachment to an
/// engine. Confined to `queue`: every member is used there only.
final class MusicStream: @unchecked Sendable {
    let player: AVAudioPlayerNode
    /// Host time the last `start(at:)` passed to the player.
    private(set) var startHostTime: UInt64?
    /// Segments ever scheduled.
    private(set) var scheduledSegmentCountForTesting = 0

    private let file: AVAudioFile
    private let region: MusicLoopRegion
    private let queue: DispatchQueue
    private var generation = 0

    init(file: AVAudioFile, region: MusicLoopRegion, player: AVAudioPlayerNode, queue: DispatchQueue) {
        self.file = file
        self.region = region
        self.player = player
        self.queue = queue
    }

    func start(at time: AVAudioTime?) {
        scheduleSegment()
        scheduleSegment()
        startHostTime = time?.hostTime
        player.play(at: time)
    }

    func stop() {
        // Before player.stop(), so the completions it fires do not reschedule.
        generation += 1
        player.stop()
    }

    private func scheduleSegment() {
        let scheduledGeneration = generation
        scheduledSegmentCountForTesting += 1
        player.scheduleSegment(file, startingFrame: region.startFrame, frameCount: region.frameCount,
                               at: nil, completionCallbackType: .dataConsumed) { [weak self] _ in
            // Never sync: player.stop() on the queue can wait for this handler.
            self?.queue.async { [weak self] in
                guard let self, self.generation == scheduledGeneration else { return }
                self.scheduleSegment()
            }
        }
    }
}
