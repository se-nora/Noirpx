import AVFoundation
import Foundation
import SimulationCore

#if os(macOS)
import AppKit
#endif

/// Host-side audio engine: `AVAudioEngine` playback wired to `AudioPlayback`.
///
/// `play(_:)` is called synchronously from the fixed simulation tick on any
/// thread. It is non-blocking: lock the router, map the event → `SoundID`,
/// compute `effectiveVolume` at play time, look up the decoded sound, enqueue
/// into the bounded pending buffer, and dispatch `audioQueue.async`. Returns
/// immediately (< 1 ms per call even under burst).
///
/// Sound effects are the catalog's takes, decoded to mono buffers at init: on a
/// background queue in `.real` mode, so a key is silent until it is ready, and
/// before init returns in the test modes. `play(_:)` never reads a file.
///
/// Music is not event-driven: `setMusicCue(_:)` streams the loop region of at
/// most `openMusicFileCap` files and crossfades between cues. Neither are the
/// ambience beds: `setAmbienceBed(_:)` loops one more file on a player of its
/// own, at the music volume times the bed's gain.
///
/// A drained `explosionMedium` or `explosionHigh` that gets a voice ducks the
/// music, ambient and voice bus mixers through a `BusDucker`, stepped at 1/60 s
/// by the same ticker as the music crossfade; the sfx and master mixers are
/// never ducked. Drained combat sounds (`SoundID.musicIntensityContribution`)
/// raise a `MusicIntensity`, while a biome track with a layer 1 is live, that
/// the same ticker steps; it scales each biome's layer 1 and resets on
/// `.ambientStop` and on engine restart. The router maps `.ambientBed` and `.ambientStop` to `.music`
/// and every other sound to `.sfx`, music players connect to the music mixer
/// and the bed player to the ambient mixer: an `.ambientBed` trace reports the
/// music gain while the bed is attenuated by the ambient gain, and no sound
/// routes to `.ambient` or `.voice` today. Only `.real` mode runs the ticker;
/// `.skipped` records the gains `advanceBusDuckerForTesting(steps:)` moves, and
/// `.deterministic` and `.disabled` never duck.
///
/// All `AVAudioEngine` mutations happen exclusively on `audioQueue`, so the
/// engine is a single-owner thread (serial queue). `AudioRouter` state is
/// NSLock-protected and can be read from any thread.
///
/// `engineStartMode: .skipped` is used by hardware-free unit tests: in that
/// mode the mixer graph is configured and the AVAudioEngine is started (errors
/// are captured into `failed`), but no AVAudioSession is activated. drainPending
/// forwards captured `(SoundID, Float, Float)` pairs to `router.sink` and also
/// emits `MixerTrace` records via `mixerSink` for each drained event.
///
/// `engineStartMode: .deterministic` is the third hardware-free test mode: no
/// AVAudioSession, no graph, no engine start. drainPending mixes each drained
/// event, resampled by its play-time Doppler rate, into one mono float32
/// 44.1 kHz in-memory buffer at a sample offset derived from the event tick,
/// so `renderDeterministicBuffer()` is byte identical for identical event
/// sequences, and reports every mixed event to `router.deterministicSink`.
///
/// While `worldProvider` is set, `play(_:)` also muffles a positioned sound by
/// the occluding cells between it and the listener. In `.deterministic` mode
/// occlusion is NOT applied at play time; it is computed in `drainPending()`
/// using the provider and listener position captured at drain time, so that
/// `renderDeterministicBuffer()` reflects occlusion identically across runs.
/// Pan, gain and the Doppler rate are computed at play time from the
/// play-time listener position and velocity.
/// In `.deterministic` mode, `router.deterministicSink` receives the
/// **occluded** effective volume; in other modes it receives the pre-occlusion volume.

/// Extracts the spatial position from an `AudioEvent`, or `nil` for positionless events.
extension AudioEvent {
    var position: CellPosition? {
        switch self {
        case .explosion(let center, _, _, _): return center
        case .spellCast(let origin, _, _, _): return origin
        case .creatureHurt(_, let position, _, _, _, _): return position
        case .creatureDeath(_, let position, _, _, _): return position
        case .materialContact(_, _, let position, _, _): return position
        case .ambientBed: return nil
        case .ambientStop: return nil
        case .playerHurt(let position, _, _): return position
        case .playerDeath(let position, _): return position
        case .goldPickup(let position, _, _): return position
        case .flaskCollect(let position, _, _): return position
        case .flaskPour(let position, _, _): return position
        case .flaskThrow(let impact, _): return impact
        case .spellHit(let position, _): return position
        }
    }
    var velocity: CellVelocity? {
        switch self {
        case .explosion(_, _, let velocity, _): return velocity
        case .spellCast(_, _, let velocity, _): return velocity
        case .creatureHurt(_, _, _, let velocity, _, _): return velocity
        case .creatureDeath(_, _, let velocity, _, _): return velocity
        case .materialContact: return nil
        case .ambientBed: return nil
        case .ambientStop: return nil
        case .playerHurt: return nil
        case .playerDeath: return nil
        case .goldPickup: return nil
        case .flaskCollect: return nil
        case .flaskPour: return nil
        case .flaskThrow: return nil
        case .spellHit: return nil
        }
    }
    var tick: UInt64 {
        switch self {
        case .explosion(_, _, _, let tick): return tick
        case .spellCast(_, _, _, let tick): return tick
        case .creatureHurt(_, _, _, _, _, let tick): return tick
        case .creatureDeath(_, _, _, _, let tick): return tick
        case .materialContact(_, _, _, _, let tick): return tick
        case .ambientBed(_, let tick): return tick
        case .ambientStop(let tick): return tick
        case .playerHurt(_, _, let tick): return tick
        case .playerDeath(_, let tick): return tick
        case .goldPickup(_, _, let tick): return tick
        case .flaskCollect(_, _, let tick): return tick
        case .flaskPour(_, _, let tick): return tick
        case .flaskThrow(_, let tick): return tick
        case .spellHit(_, let tick): return tick
        }
    }
}

/// Host-side read seam into the world for audio occlusion. Nil means the cell
/// is unknown and counts as open.
protocol WorldProvider: Sendable {
    func material(at position: CellPosition) -> Material?
}

/// Occlusion view over a published snapshot: the previous tick's completed
/// state. Nil outside `Simulation.coordinateBounds`; a chunk the snapshot does
/// not hold reads `.empty` (open).
final class SnapshotWorldProvider: WorldProvider {
    let snapshot: SimulationSnapshot

    init(snapshot: SimulationSnapshot) {
        self.snapshot = snapshot
    }

    func material(at position: CellPosition) -> Material? {
        guard Simulation.coordinateBounds.contains(position.x),
              Simulation.coordinateBounds.contains(position.y) else { return nil }
        // Cannot throw after the bounds check.
        return try? snapshot.material(at: position)
    }
}

/// Worker-to-engine seam: the worker installs a world for one tick, then nil.
protocol AudioOcclusionWorldSink: AnyObject, Sendable {
    func setTickOcclusionWorld(_ world: (any WorldProvider)?)
}

extension AudioEngine: AudioOcclusionWorldSink {
    /// Stores `world` into `worldProvider` in `.real` and `.skipped`; no-op in
    /// `.deterministic` (drain-time occlusion would depend on worker timing)
    /// and `.disabled` (wasted walks). A directly assigned provider is never
    /// replaced or cleared there.
    func setTickOcclusionWorld(_ world: (any WorldProvider)?) {
        guard engineStartMode == .real || engineStartMode == .skipped else { return }
        worldProvider = world
    }
}

final class AudioEngine: AudioPlayback, @unchecked Sendable {

    enum EngineStartMode: Sendable {
        case real
        case skipped
        /// No audio output at all: the graph is never configured, the engine
        /// never starts, and drained events are dropped (headless mode).
        case disabled
        /// No audio output: the graph is never configured and the engine never
        /// starts. Drained events are mixed into an in-memory mono buffer at
        /// tick-derived sample offsets (see `renderDeterministicBuffer()`).
        /// Test-only: the pending cap is not applied, so pending is unbounded.
        case deterministic
    }

    private struct PendingItem: @unchecked Sendable {
        let soundID: AudioRouter.SoundID
        let volume: Float
        /// Gain from distance and occlusion times the contact intensity: the
        /// loudness without the volume settings, so a mute leaves it unchanged.
        let level: Float
        let pan: Float
        /// Nil for ambient events, and for an event with nothing loaded that
        /// `.skipped` mode still reports to its sinks.
        let sound: LoadedSound?
        let soundKey: String?
        let position: CellPosition?
        let tick: UInt64
        /// Combined Doppler × vocal pitch multiplier (clamped to [0.5, 2.0]).
        /// Vocal pitch variation applies to `.creatureHurt`/`.creatureDeath` only.
        let rate: Float
    }

    /// Trace record emitted by .skipped mode for each drained event.
    /// Separate from the existing `(SoundID, Float, Float)` `sink` path.
    public struct MixerTrace: Equatable, Sendable {
        public let soundID: AudioRouter.SoundID
        public let bus: AudioRouter.Bus
        public let priority: UInt8
        public let voiceIndex: Int?
        public let tick: UInt64
        /// Duck gain of the item's own bus when it was drained.
        public let duckGain: Float
        public let effectiveVolume: Float
        /// Combined Doppler × vocal pitch multiplier (clamped to [0.5, 2.0]) the drained item carries (`PendingItem.rate`); `.skipped` never resamples.
        public let rate: Float

        public init(soundID: AudioRouter.SoundID, bus: AudioRouter.Bus, priority: UInt8,
                    voiceIndex: Int?, tick: UInt64, duckGain: Float, effectiveVolume: Float,
                    rate: Float) {
            self.soundID = soundID
            self.bus = bus
            self.priority = priority
            self.voiceIndex = voiceIndex
            self.tick = tick
            self.duckGain = duckGain
            self.effectiveVolume = effectiveVolume
            self.rate = rate
        }
    }

    static let pendingCap = 256
    private static let openMusicFileCap = 4
    private static let musicChangeLogCapacity = 64

    let router: AudioRouter
    private let engineStartMode: EngineStartMode
    let assetLoader: AudioAssetLoading
    // Sound keys, takes and gains from AudioManifest.json. This and the key
    // tables are assigned once in init, so play() reads them without a lock.
    private let soundCatalog: SoundCatalog
    private let spellCastKeys: [String: String]
    private let creatureHurtKeys: [Creature.Kind: String]
    private let creatureDeathKeys: [Creature.Kind: String]
    // Indexed [material.rawValue][secondary or material rawValue].
    private let contactKeys: [[String?]]
    // Loop regions by music asset name, from the manifest's `music` section.
    private let musicLoops: [String: MusicLoopRegion]
    // Decoded sounds, published by the preload and read by play().
    private var loadedSounds: [String: LoadedSound] = [:]
    private var reportedSilentKeys: Set<String> = []
    // Protects loadedSounds and reportedSilentKeys.
    private let cacheLock = NSLock()
    private let preloadQueue = DispatchQueue(label: "noirpx.audio.preload", qos: .utility)

    // Serial queue owning every AVAudioEngine mutation.
    let audioQueue = DispatchQueue(label: "noirpx.audio.engine", qos: .userInitiated)

    // Listener position and velocity (character body center). Updated from GameModel on the
    // main thread; read from play() on the tick thread. Protected by listenerLock.
    // `_listenerPosition` and `_listenerVelocity` are the published values play() reads;
    // the smoothed state below feeds them through `updateListener(target:tick:)`.
    private let listenerLock = NSLock()
    private var _listenerPosition: CellPosition?
    private var _listenerVelocity: CellVelocity = .zero
    private var _listenerSmoothedPosition: SIMD2<Float>?
    private var _listenerSmoothedVelocity: SIMD2<Float> = .zero
    private var _listenerLastTick: UInt64?
    private var _listenerSmoothingHalfLifeTicks = AudioEngine.defaultListenerSmoothingHalfLifeTicks
    private var _listenerSmoothingAlpha = AudioEngine.smoothingAlpha(halfLifeTicks: AudioEngine.defaultListenerSmoothingHalfLifeTicks)

    /// Half-life, in sim ticks, of the listener's approach to its target.
    static let defaultListenerSmoothingHalfLifeTicks = 6
    /// Accepted half-life range, in sim ticks.
    private static let listenerSmoothingHalfLifeRange = 1...600
    /// One `updateListener` call steps at most this many half-lives; a longer gap is
    /// converged to within 2^-32 of the remaining distance anyway.
    static let listenerCatchUpHalfLives = 32

    private static func smoothingAlpha(halfLifeTicks: Int) -> Float {
        1 - exp2f(-1 / Float(halfLifeTicks))
    }

    /// Rounds a smoothed coordinate to the published cell. The value is always finite
    /// (seeds and targets are `Float(Int)`, alpha is in (0, 0.5]); the non-finite branch
    /// is a last-line guard so the conversion never traps.
    private static func publishedCoordinate(_ value: Float) -> Int {
        value.isFinite ? Int(min(max(value.rounded(), -1.0e9), 1.0e9)) : 0
    }

    /// Rounds a smoothed velocity component to the published Int8 cells/tick. The value is
    /// always finite (seeds and targets are `Float(Int)`, alpha is in (0, 0.5]); the
    /// non-finite branch is a last-line guard so the conversion never traps.
    private static func publishedVelocityComponent(_ value: Float) -> Int8 {
        value.isFinite ? Int8(min(max(value.rounded(), -128), 127)) : 0
    }

    /// Current listener position (character center). Thread-safe accessor.
    /// Setting it is an immediate hard set: the smoothing state is cleared, so the next
    /// `updateListener` call seeds from its target. Setting nil also zeroes the velocity;
    /// a non-nil value leaves the velocity alone.
    var listenerPosition: CellPosition? {
        get { listenerLock.withLock { _listenerPosition } }
        set {
            listenerLock.withLock {
                _listenerPosition = newValue
                _listenerSmoothedPosition = nil
                _listenerSmoothedVelocity = .zero
                _listenerLastTick = nil
                if newValue == nil { _listenerVelocity = .zero }
            }
        }
    }

    /// Current listener velocity in cells per tick. Thread-safe accessor.
    var listenerVelocity: CellVelocity {
        get { listenerLock.withLock { _listenerVelocity } }
        set { listenerLock.withLock { _listenerVelocity = newValue } }
    }

    /// Half-life, in sim ticks, of the listener smoothing. Clamped to 1...600; setting it
    /// recomputes the per-tick factor and keeps the current smoothed state.
    var listenerSmoothingHalfLifeTicks: Int {
        get { listenerLock.withLock { _listenerSmoothingHalfLifeTicks } }
        set {
            let clamped = min(max(newValue, Self.listenerSmoothingHalfLifeRange.lowerBound),
                              Self.listenerSmoothingHalfLifeRange.upperBound)
            let alpha = Self.smoothingAlpha(halfLifeTicks: clamped)
            listenerLock.withLock {
                _listenerSmoothingHalfLifeTicks = clamped
                _listenerSmoothingAlpha = alpha
            }
        }
    }

    /// Smoothed listener position before rounding to a cell; nil when unseeded. Test seam.
    var smoothedListenerPosition: SIMD2<Float>? {
        listenerLock.withLock { _listenerSmoothedPosition }
    }

    /// Smoothed listener velocity in cells per tick before rounding; the displacement of the
    /// last stepped tick. Test seam.
    var smoothedListenerVelocity: SIMD2<Float> {
        listenerLock.withLock { _listenerSmoothedVelocity }
    }

    /// Moves the listener toward `target` (the character body center) for sim tick `tick`
    /// and publishes the rounded position and the velocity of the smoothed motion.
    ///
    /// Each elapsed tick moves the smoothed position `alpha` of the remaining distance
    /// (alpha = 1 - 2^(-1/halfLife)), so the motion follows sim time, not frame rate.
    /// A nil target clears the listener. The first target, a target after a hard
    /// `listenerPosition` set, and a tick lower than the previous one seed the listener
    /// exactly at the target with zero velocity. The same tick again changes nothing.
    ///
    /// The velocity is the displacement of the last stepped tick, so one call spanning n
    /// ticks equals n single-tick calls bit for bit while n is at most
    /// `listenerCatchUpHalfLives * halfLife`; a longer gap steps that many ticks, by which
    /// point the state is converged. alpha comes from `exp2f`, so the result is
    /// deterministic on one architecture, not bit-identical across architectures.
    func updateListener(target: CellPosition?, tick: UInt64) {
        listenerLock.withLock {
            guard let target else {
                _listenerSmoothedPosition = nil
                _listenerSmoothedVelocity = .zero
                _listenerLastTick = nil
                _listenerPosition = nil
                _listenerVelocity = .zero
                return
            }
            let targetPoint = SIMD2<Float>(Float(target.x), Float(target.y))
            guard var smoothed = _listenerSmoothedPosition,
                  let lastTick = _listenerLastTick,
                  tick >= lastTick else {
                _listenerSmoothedPosition = targetPoint
                _listenerSmoothedVelocity = .zero
                _listenerLastTick = tick
                _listenerPosition = target
                _listenerVelocity = .zero
                return
            }
            guard tick > lastTick else { return }

            let maxSteps = UInt64(Self.listenerCatchUpHalfLives * _listenerSmoothingHalfLifeTicks)
            let steps = Int(min(tick - lastTick, maxSteps))
            let alpha = _listenerSmoothingAlpha
            var velocity = _listenerSmoothedVelocity
            for _ in 0..<steps {
                let previous = smoothed
                smoothed += (targetPoint - smoothed) * alpha
                velocity = smoothed - previous
            }
            _listenerSmoothedPosition = smoothed
            _listenerSmoothedVelocity = velocity
            _listenerLastTick = tick
            _listenerPosition = CellPosition(x: Self.publishedCoordinate(smoothed.x),
                                             y: Self.publishedCoordinate(smoothed.y))
            _listenerVelocity = CellVelocity(dx: Self.publishedVelocityComponent(velocity.x),
                                             dy: Self.publishedVelocityComponent(velocity.y))
        }
    }

    // World read seam for occlusion; read once per play() for non-deterministic modes,
    // and once per drainPending() batch for .deterministic mode. Protected by
    // worldProviderLock, never nested with listenerLock.
    private let worldProviderLock = NSLock()
    private var _worldProvider: (any WorldProvider)?

    /// World that occludes positioned sounds, or nil (default) for none.
    /// Held strongly. Thread-safe accessor.
    var worldProvider: (any WorldProvider)? {
        get { worldProviderLock.withLock { _worldProvider } }
        set { worldProviderLock.withLock { _worldProvider = newValue } }
    }

    // Pending buffer — mutated only on audioQueue except `play()`, which
    // appends under `pendingLock` and dispatches.
    private let pendingLock = NSLock()
    private var pending: [PendingItem] = []
    // Test-only flag: when false, drainPending() returns without clearing
    // so tests can inspect the bounded queue before drain runs.
    private var drainEnabled = true

    // Graph state — touched only on audioQueue.
    private let engine = AVAudioEngine()
    private let sfxMixer = AVAudioMixerNode()
    private let ambientMixer = AVAudioMixerNode()
    private let musicMixer = AVAudioMixerNode()
    private let voiceMixer = AVAudioMixerNode()
    private let stingerMixer = AVAudioMixerNode()
    private let masterMixer = AVAudioMixerNode()
    // Fixed indexed pool of 128 AVAudioPlayerNode, replacing the per-SoundID
    // `players` dictionary. VoiceAllocator owns index assignment; this pool
    // holds the nodes.
    private var voicePool: [AVAudioPlayerNode] = []
    // Maps voiceIndex → bus it is currently connected to, for reconnection on steal.
    private var voiceBusMap: [Int: AudioRouter.Bus] = [:]
    // Pure voice allocator with priority stealing (Foundation-only).
    private var voiceAllocator = VoiceAllocator()
    // Completions whose voice a newer sound already held; accessed only on audioQueue.
    private var ignoredVoiceReleaseCount = 0
    // Buffers asked of playbackBuffer(_:rate:) and how many of those it
    // resampled; accessed only on audioQueue.
    private var playbackBufferRequestCount = 0
    private var resampledBufferCount = 0
    // Rate of each of the last 16 playbackBuffer requests, indexed by request
    // number modulo capacity; written in place, no allocation. audioQueue only.
    private static let playbackRateLogCapacity = 16
    private var playbackRateLog = [Float](repeating: 0, count: playbackRateLogCapacity)
    private var graphConfigured = false
    private var started = false
    private var failed = false
    // Engine restarts attempted and failed; accessed only on audioQueue.
    private var engineRestartAttemptCount = 0
    private var engineRestartFailureCount = 0
    // Test seam: engine starts still to fail; accessed only on audioQueue.
    private var forcedEngineStartFailureCount = 0
    private struct ForcedEngineStartFailure: Error {}
    // Last cue and bed key asked for, replayed by the restart that ends a
    // failure; accessed only on audioQueue.
    private var requestedMusicCue = MusicCue.silence
    private var requestedBedKey: String? = nil
    // Started and not stopped by the system since.
    private var isOutputRunning: Bool { started && engine.isRunning }

    // Deterministic mode: frames per simulation tick (44100 / 60 by default).
    private let deterministicSamplesPerTick: Int
    // Deterministic mix state — touched only on audioQueue. `deterministicSamples`
    // holds the mono mix (its count is the capacity); `deterministicFirstTick`
    // is the tick of the first item ever mixed; `deterministicLastWrittenFrame`
    // is the largest end frame written so far.
    private var deterministicSamples: [Float] = []
    private var deterministicFirstTick: UInt64?
    private var deterministicLastWrittenFrame = 0
    private static let deterministicInitialCapacity = 44_100
    // Test-only override: when non-nil, forces all events to resample at this
    // rate instead of their combined Doppler × vocal rate. Used by tests to
    // render the same event sequence at a fixed rate (e.g., 1.0).
    private var deterministicForcedRate: Float? = nil

    // MARK: - Internal test accessors

    /// The underlying AVAudioEngine instance (for test introspection).
    internal var avEngine: AVAudioEngine { engine }

    /// Bus mixer nodes (for test introspection of graph connectivity).
    internal var sfxMixerNode: AVAudioMixerNode { sfxMixer }
    internal var ambientMixerNode: AVAudioMixerNode { ambientMixer }
    internal var musicMixerNode: AVAudioMixerNode { musicMixer }
    internal var voiceMixerNode: AVAudioMixerNode { voiceMixer }
    internal var stingerMixerNodeForTesting: AVAudioMixerNode { stingerMixer }
    internal var masterMixerNode: AVAudioMixerNode { masterMixer }

    /// Format every voice-pool buffer must match (float32 44.1 kHz mono).
    internal var voiceBufferFormatForTesting: AVAudioFormat { bufferFormat }

    /// Force graph configuration (normally lazy on first drain in .real mode).
    internal func configureGraphIfNeededForTesting() {
        audioQueue.sync { configureGraphIfNeeded() }
    }

    /// True once the audio output engine has been started.
    internal var isEngineRunningForTesting: Bool {
        audioQueue.sync { engine.isRunning }
    }

    /// Occupied pooled voices, and completions ignored because a newer sound held the voice.
    internal var voicePoolCountsForTesting: (occupied: Int, ignoredReleases: Int) {
        audioQueue.sync { (voiceAllocator.occupiedCount, ignoredVoiceReleaseCount) }
    }

    /// Whether the allocator holds the voice and whether its node is playing.
    internal func voiceStateForTesting(_ voiceIndex: Int) -> (isAllocated: Bool, isPlaying: Bool) {
        audioQueue.sync {
            (voiceAllocator.slotStates()[voiceIndex].bus != nil, voicePool[voiceIndex].isPlaying)
        }
    }

    /// Buffers chosen for playback and how many of those were resampled.
    internal var playbackBufferCountsForTesting: (requested: Int, resampled: Int) {
        audioQueue.sync { (playbackBufferRequestCount, resampledBufferCount) }
    }

    /// Rates of the most recent playbackBuffer requests (at most 16), oldest first.
    internal var recentPlaybackRatesForTesting: [Float] {
        audioQueue.sync {
            let capacity = Self.playbackRateLogCapacity
            let count = min(playbackBufferRequestCount, capacity)
            return (playbackBufferRequestCount - count ..< playbackBufferRequestCount)
                .map { playbackRateLog[$0 % capacity] }
        }
    }

    /// Synchronously drain the pending buffer on the audio queue (for tests).
    internal func drainPendingForTesting() {
        audioQueue.sync { drainPending() }
    }

    /// Lifecycle notification tokens this engine registered.
    internal var lifecycleObserverCountForTesting: Int { lifecycleObservers.count }

    /// Engine restarts attempted and failed so far.
    internal var engineRestartCountsForTesting: (attempts: Int, failures: Int) {
        audioQueue.sync { (engineRestartAttemptCount, engineRestartFailureCount) }
    }

    /// The next `count` engine starts (first start or restart) fail as if
    /// `AVAudioEngine.start()` threw.
    internal func failNextEngineStartsForTesting(_ count: Int) {
        precondition(count >= 0, "count must not be negative")
        audioQueue.sync { forcedEngineStartFailureCount = count }
    }

    // mixerSink — separate from router.sink; invoked only from audioQueue (serial).
    private let mixerSinkLock = NSLock()
    private var _mixerSink: (@Sendable (MixerTrace) -> Void)?

    /// Tick counter — incremented once per non-empty drainPending() batch.
    /// Accessed ONLY on audioQueue.
    private var _drainTick: UInt64 = 0

    /// Public accessor for mixerSink under its own lock (avoids lock ordering
    /// with router.lock / pendingLock).
    public var mixerSink: (@Sendable (MixerTrace) -> Void)? {
        get { mixerSinkLock.withLock { _mixerSink } }
        set { mixerSinkLock.withLock { _mixerSink = newValue } }
    }

    // A cue's streams, indexed by layer (0 = base, 1 = layer1).
    private typealias MusicTrack = [MusicStream]

    // Music state, accessed ONLY on audioQueue. `musicTracks` holds every live
    // track by cue key; silence never has one.
    private var musicTracks: [String: MusicTrack] = [:]
    private var currentMusicKey = MusicCue.silenceKey
    // Nil only when no crossfade is running.
    private var crossfadeTargetKey: String?
    private var crossfadeStep: Int = 0
    // Gain of each live track when the running crossfade started; the steady
    // state is [current: 1].
    private var crossfadeStartGains: [String: Float] = [:]
    private var lastKnownMusicVolume: Float = 1.0
    private var stepTickPending: Bool = false
    private let crossfadeTotalSteps: Int = 120
    private let stepTickInterval: TimeInterval = 1.0 / 60.0
    // Ducks the music, ambient and voice buses; accessed ONLY on audioQueue.
    private var busDucker = BusDucker()
    // Drives the music layer 1 gain; accessed ONLY on audioQueue.
    private var musicIntensity = MusicIntensity()
    private var peakOpenMusicFileCount = 0
    private var musicChangeLog: [String] = []
    private var isInterrupted = false

    // Ambience bed state, accessed ONLY on audioQueue. `bedStream` is nil
    // without a bed, and wherever beds are not played.
    private let bedPlayer = AVAudioPlayerNode()
    private var bedStream: MusicStream?
    private var currentBedKey: String?
    // The format `bedPlayer` is connected with; nil until it is connected.
    private var bedFormat: AVAudioFormat?
    private var bedLogSink: (@Sendable (String) -> Void)?

    // Stinger state, accessed ONLY on audioQueue. `stingerPlayer` stays
    // attached once the graph is configured and feeds the master through
    // `stingerMixer`, which is connected before the engine starts: a runtime
    // connection into the running `masterMixer` would leave pooled voices
    // disconnected. `stinger` is nil while none plays.
    private let stingerPlayer = AVAudioPlayerNode()
    private var stinger: StingerStream?
    // The format `stingerPlayer` is connected with; nil until it is connected.
    private var stingerFormat: AVAudioFormat?
    private var reportedStingerErrors: Set<String> = []
    private var stingerLogSink: (@Sendable (String) -> Void)?

    // Fire crackle loop state, accessed ONLY on audioQueue. `fireLoopSource` is
    // nil without a loop that can play; `fireLoop` is nil while none plays.
    private struct FireLoopSource {
        let file: AVAudioFile
        let region: MusicLoopRegion
        let gain: Float
    }
    private struct FireLoop {
        let stream: MusicStream
        var level: FireLoopLevel
    }
    private let fireLoopPlayer = AVAudioPlayerNode()
    private var fireLoopSource: FireLoopSource?
    private var fireLoop: FireLoop?
    private var fireLoopLogSink: (@Sendable (String) -> Void)?

    // Lifecycle observers removed in deinit.
    private var lifecycleObservers: [Any] = []

    // 44.1 kHz mono float32: the one concrete format for every synthetic
    // buffer and voice player (see PLAN.md spec §2.5); the live buses use
    // `busOutputFormat`.
    private let bufferFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 44_100,
        channels: 1,
        interleaved: false
    )!

    // Buses are stereo so music keeps its image and per-voice pan acts at the mixer input.
    private let busOutputFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 44_100,
        channels: 2,
        interleaved: false
    )!

    // Retrigger cooldown: last play tick per catalog key and bucket.
    // Key format: "soundKey|bx|by". Accessed ONLY on audioQueue.
    private var lastPlayTickByKeyBucket: [String: UInt64] = [:]
    // Take variation, accessed ONLY on audioQueue.
    private var takePicker: TakePicker
    private var lastPickedTakes: [String: Int] = [:]

    /// The catalog key a material contact plays: the pair key
    /// `impact-<a>-<b>` (names in alphabetical order), else `impact-water` or
    /// `impact-fire` when the pair holds that material, else
    /// `impact-<primary>`, else `materialContact`. Each only if `sounds` has
    /// it; nil when none does.
    static func resolveMaterialContactKey(
        material: Material,
        secondaryMaterial: Material?,
        sounds: [String: SoundCatalog.Sound]
    ) -> String? {
        let other = secondaryMaterial ?? material
        let names = [material.assetName, other.assetName].sorted()
        var candidates = ["impact-\(names[0])-\(names[1])"]
        if material == .water || other == .water { candidates.append("impact-water") }
        if material == .fire || other == .fire { candidates.append("impact-fire") }
        candidates.append("impact-\(material.assetName)")
        candidates.append("materialContact")
        return candidates.first { sounds[$0] != nil }
    }

    private static func buildContactKeys(sounds: [String: SoundCatalog.Sound]) -> [[String?]] {
        let count = Material.allCases.count
        var keys = [[String?]](repeating: [String?](repeating: nil, count: count), count: count)
        for material in Material.allCases {
            for other in Material.allCases {
                keys[Int(material.rawValue)][Int(other.rawValue)] = resolveMaterialContactKey(
                    material: material, secondaryMaterial: other, sounds: sounds)
            }
        }
        return keys
    }

    /// Each kind's `<prefix>-<speciesId>` key, else the generic `<prefix>`; a
    /// kind is absent when the catalog has neither.
    private static func buildCreatureKeys(
        prefix: String,
        sounds: [String: SoundCatalog.Sound]
    ) -> [Creature.Kind: String] {
        var keys: [Creature.Kind: String] = [:]
        for kind in Creature.Kind.allCases {
            let speciesKey = "\(prefix)-\(species(for: kind).id)"
            keys[kind] = sounds[speciesKey] != nil ? speciesKey : (sounds[prefix] != nil ? prefix : nil)
        }
        return keys
    }

    private static func buildSpellCastKeys(sounds: [String: SoundCatalog.Sound]) -> [String: String] {
        let prefix = "spellCast-"
        return Dictionary(uniqueKeysWithValues: sounds.keys
            .filter { $0.hasPrefix(prefix) }
            .map { (String($0.dropFirst(prefix.count)), $0) })
    }

    init(router: AudioRouter = AudioRouter(storage: UserDefaultsStorage()),
         engineStartMode: EngineStartMode = .real,
         assetLoader: AudioAssetLoading = AudioAssetLoader(),
         deterministicSamplesPerTick: Int = 735,
         soundCatalog: SoundCatalog? = nil,
         takeSeed: UInt64 = 0x4E6F_6972_5346_5831,
         preloadSynchronously: Bool? = nil) {
        precondition(deterministicSamplesPerTick >= 1,
                     "AudioEngine: deterministicSamplesPerTick must be >= 1, got \(deterministicSamplesPerTick)")
        self.router = router
        self.engineStartMode = engineStartMode
        self.assetLoader = assetLoader
        self.deterministicSamplesPerTick = deterministicSamplesPerTick
        let bundle = (assetLoader as? AudioAssetLoader)?.bundle ?? Bundle.main
        let catalog = soundCatalog ?? SoundCatalog.load(from: bundle)
        self.soundCatalog = catalog
        self.musicLoops = Self.loadMusicLoops(from: bundle)
        self.takePicker = TakePicker(seed: takeSeed)
        // Built here so play() makes no key strings.
        self.spellCastKeys = Self.buildSpellCastKeys(sounds: catalog.sounds)
        self.creatureHurtKeys = Self.buildCreatureKeys(prefix: "creatureHurt", sounds: catalog.sounds)
        self.creatureDeathKeys = Self.buildCreatureKeys(prefix: "creatureDeath", sounds: catalog.sounds)
        self.contactKeys = Self.buildContactKeys(sounds: catalog.sounds)

        if engineStartMode == .real {
            setupAudioSession()
        }
        registerLifecycleObservers()
        router.setVolumeObserver { [weak self] in self?.refreshMusicVolume() }

        // `.disabled` plays nothing, so it decodes nothing.
        guard engineStartMode != .disabled else { return }
        if preloadSynchronously ?? (engineStartMode != .real) {
            preloadSounds()
        } else {
            preloadQueue.async { [weak self] in self?.preloadSounds() }
        }
    }

    private static func loadMusicLoops(from bundle: Bundle) -> [String: MusicLoopRegion] {
        guard let url = bundle.url(forResource: "AudioManifest", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["version"] as? Int == 3,
              let music = json["music"] as? [String: [String: Any]] else {
            return [:]
        }
        // An invalid entry is left out, so a cue naming it logs and stays silent.
        return music.compactMapValues { entry in
            guard let start = entry["loopStartFrame"] as? Int, start >= 0,
                  let count = (entry["loopFrames"] as? Int).flatMap(AVAudioFrameCount.init(exactly:)),
                  count > 0 else { return nil }
            return MusicLoopRegion(startFrame: AVAudioFramePosition(start), frameCount: count)
        }
    }

    /// Decodes every key's takes in key order and publishes each as it is
    /// ready. A take that fails is left out; a key with none is not published.
    private func preloadSounds() {
        for (key, sound) in soundCatalog.sounds.sorted(by: { $0.key < $1.key }) {
            let takes = sound.takes.compactMap { assetLoader.loadTake($0, gain: sound.gain) }
            guard !takes.isEmpty else {
                Logger.audio.error("sfx \(key): no take loaded, silent")
                continue
            }
            let loaded = LoadedSound(takes: takes, retriggerTicks: sound.retriggerTicks)
            cacheLock.withLock { loadedSounds[key] = loaded }
        }
        let (keyCount, buffers) = cacheLock.withLock { (loadedSounds.count, distinctLoadedBuffers) }
        Logger.audio.info("sfx preload \(keyCount) keys \(buffers.count) takes \(Self.byteCount(buffers)) bytes")
    }

    /// Takes shared by several keys count once. Read under cacheLock.
    private var distinctLoadedBuffers: [AVAudioPCMBuffer] {
        var seen: Set<ObjectIdentifier> = []
        return loadedSounds.values.flatMap(\.takes).filter { seen.insert(ObjectIdentifier($0)).inserted }
    }

    /// Sample bytes of mono float32 buffers.
    private static func byteCount(_ buffers: [AVAudioPCMBuffer]) -> Int {
        buffers.reduce(0) { $0 + Int($1.frameLength) * MemoryLayout<Float>.size }
    }

    deinit {
        lifecycleObservers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    // MARK: - AudioPlayback

    func play(_ event: AudioEvent) {
        let soundID = router.soundID(for: event)
        // Volume computed at play time, under the router lock: the value
        // enqueued with the event is the value in effect when it arrived.
        let baseVolume = router.effectiveVolume(for: soundID)
        let key = soundKey(for: event, soundID: soundID)
        let sound = key.flatMap { key in cacheLock.withLock { loadedSounds[key] } }

        // A key that is unknown or not decoded yet is silent; nothing is read
        // here. ambientBed/ambientStop never carry a sound and are always
        // enqueued.
        if sound == nil && soundID != .ambientBed && soundID != .ambientStop {
            reportSilentKey(key)
            // .deterministic returns like .real so the rendered set of
            // events equals the set .real would play.
            if engineStartMode == .real || engineStartMode == .deterministic {
                return
            }
            // .skipped: enqueue anyway (no sound) so sink fires with soundID/volume.
        }

        // Compute spatial parameters (pan, gain, rate).
        // In non-deterministic modes the listener and the world provider are each
        // taken once under their own lock; no engine lock is held while the
        // provider is called. In .deterministic mode occlusion is deferred to
        // drainPending() so that renderDeterministicBuffer() reflects occlusion
        // identically across runs; pan, gain and the Doppler rate are still
        // computed here from the play-time listener position and velocity.
        // ambientBed is positionless → pan 0, gain 1.
        var pan: Float = 0
        var gain: Float = 1
        var rate: Float = 1
        if soundID != .ambientBed, let eventPos = event.position {
            if engineStartMode == .deterministic {
                // Deterministic mode: pan, gain and Doppler rate from the play-time listener
                // position and velocity; the rate is fixed here and mixed at drain.
                // Occlusion is NOT applied here; deferred to drainPending() with the
                // drain-time listener position.
                let (listener, listenerVel) = listenerLock.withLock { (_listenerPosition, _listenerVelocity) }
                let listenerPos = listener ?? eventPos // no listener → at-listener
                let mix = SpatialAudio.mix3D(eventPos: eventPos, eventVel: event.velocity ?? .zero,
                                             listenerPos: listenerPos, listenerVel: listenerVel)
                pan = mix.pan
                gain = mix.gain
                rate = mix.dopplerShift
            } else {
                // Non-deterministic modes (.real, .skipped): compute full 3D mix with Doppler
                // and apply occlusion at play time using the live provider.
                let (listener, listenerVel) = listenerLock.withLock { (_listenerPosition, _listenerVelocity) }
                if let listenerPos = listener {
                    let mix = SpatialAudio.mix3D(eventPos: eventPos, eventVel: event.velocity ?? .zero,
                                                 listenerPos: listenerPos, listenerVel: listenerVel)
                    pan = mix.pan
                    gain = mix.gain
                    rate = mix.dopplerShift
                    if gain > 0, let provider = worldProvider {
                        gain *= SpatialAudio.occlusionGain(eventPos: eventPos, listenerPos: listenerPos) {
                            provider.material(at: $0)
                        }
                    }
                }
            }
        }

        // Only creature hurt/death events get vocal pitch variation; every other
        // event keeps Doppler-only rate.
        switch event {
        case .creatureHurt(let creatureId, _, _, _, _, let tick):
            let vocalRate = VocalPitchVariation.vocalRate(creatureId: creatureId, tick: tick, isDeath: false)
            rate = min(max(rate * vocalRate, SpatialAudio.minDopplerShift), SpatialAudio.maxDopplerShift)
        case .creatureDeath(let creatureId, _, _, _, let tick):
            let vocalRate = VocalPitchVariation.vocalRate(creatureId: creatureId, tick: tick, isDeath: true)
            rate = min(max(rate * vocalRate, SpatialAudio.minDopplerShift), SpatialAudio.maxDopplerShift)
        default:
            break
        }

        let intensityScale: Float = {
            if case .materialContact(_, _, _, let intensity, _) = event {
                return Float(intensity) / 255.0
            }
            return 1.0
        }()
        let effectiveVolume = baseVolume * gain * intensityScale

        let level = gain * intensityScale

        pendingLock.lock()
        let wasEmpty = pending.isEmpty
        pending.append(PendingItem(soundID: soundID, volume: effectiveVolume, level: level, pan: pan, sound: sound, soundKey: key, position: event.position, tick: event.tick, rate: rate))
        // .deterministic skips the overflow drop: which items survive it depends
        // on how fast the async drain runs, which would break byte identity.
        if pending.count > Self.pendingCap && engineStartMode != .deterministic {
            // Priority-based overflow: drop oldest item with LOWEST priority
            let minPriority = pending.map { $0.soundID.priority }.min()!
            if let oldestLowIndex = pending.firstIndex(where: { $0.soundID.priority == minPriority }) {
                pending.remove(at: oldestLowIndex)
            }
        }
        let needsDrain = wasEmpty && !pending.isEmpty
        pendingLock.unlock()

        // In .deterministic mode, skip async drain - renderDeterministicBuffer()
        // will drain synchronously with the correct forcedRate.
        if needsDrain && engineStartMode != .deterministic {
            audioQueue.async { [weak self] in self?.drainPending() }
        }
    }

    /// The catalog key an event plays, or nil when it has none. Reads only
    /// the tables built at init.
    private func soundKey(for event: AudioEvent, soundID: AudioRouter.SoundID) -> String? {
        switch event {
        case .explosion:
            switch soundID {
            case .explosionLow: return "explosionLow"
            case .explosionMedium: return "explosionMedium"
            case .explosionHigh: return "explosionHigh"
            case .spellCast, .creatureHurt, .creatureDeath, .materialContact, .ambientBed, .ambientStop,
                 .playerHurt, .playerDeath, .goldPickup, .flaskCollect, .flaskPour, .flaskThrow, .spellHit:
                return nil
            }
        case .spellCast(_, let spellId, _, _):
            return spellCastKeys[spellId] ?? "spellCast"
        case .creatureHurt(_, _, _, _, let kind, _):
            return creatureHurtKeys[kind]
        case .creatureDeath(_, _, _, let kind, _):
            return creatureDeathKeys[kind]
        case .materialContact(let material, let secondaryMaterial, _, _, _):
            return contactKeys[Int(material.rawValue)][Int((secondaryMaterial ?? material).rawValue)]
        case .ambientBed, .ambientStop:
            return nil
        case .playerHurt:
            return "playerHurt"
        case .playerDeath:
            return "playerDeath"
        case .goldPickup:
            return "goldPickup"
        case .flaskCollect:
            return "flaskCollect"
        case .flaskPour:
            return "flaskPour"
        case .flaskThrow:
            return "flaskThrow"
        case .spellHit:
            return "spellHit"
        }
    }

    /// One line per key that was asked for and had nothing to play.
    private func reportSilentKey(_ key: String?) {
        let name = key ?? "without a catalog key"
        guard cacheLock.withLock({ reportedSilentKeys.insert(name).inserted }) else { return }
        Logger.audio.info("sfx \(name) not loaded, silent")
    }

    // MARK: - Test-accessible internals

    /// Waits for a background preload started at init.
    func waitForPreloadForTesting() {
        preloadQueue.sync {}
    }

    var decodedSoundBytesForTesting: Int {
        cacheLock.withLock { Self.byteCount(distinctLoadedBuffers) }
    }

    /// Decoded takes per published key.
    var loadedTakeCountsForTesting: [String: Int] {
        cacheLock.withLock { loadedSounds.mapValues(\.takes.count) }
    }

    func soundKeyForTesting(_ event: AudioEvent) -> String? {
        soundKey(for: event, soundID: router.soundID(for: event))
    }

    /// The take last picked for each key that has played.
    var lastPickedTakesForTesting: [String: Int] {
        audioQueue.sync { lastPickedTakes }
    }

    /// Number of items currently in the pending buffer (under lock).
    var pendingCount: Int {
        pendingLock.withLock { pending.count }
    }

    /// Snapshot of pending items (soundID, volume, pan, rate) under lock — used by tests.
    var pendingItems: [(soundID: AudioRouter.SoundID, volume: Float, pan: Float, rate: Float)] {
        pendingLock.withLock { pending.map { ($0.soundID, $0.volume, $0.pan, $0.rate) } }
    }

    /// Enables/disables drain pending execution. Tests disable drain to
    /// inspect the bounded queue before any async drain runs.
    func setDrainEnabled(_ enabled: Bool) {
        var shouldDrain = false
        pendingLock.lock()
        let wasEnabled = drainEnabled
        drainEnabled = enabled
        // If we are enabling drain and the queue is not empty, and drain was previously disabled,
        // we need to trigger a drain since the empty->non-empty transition was missed.
        if enabled && !wasEnabled && !pending.isEmpty {
            shouldDrain = true
        }
        pendingLock.unlock()
        if shouldDrain {
            audioQueue.async { [weak self] in self?.drainPending() }
        }
    }

    /// Synchronous snapshot of a live music track's layers (for tests).
    func musicLayerState(forKey key: String) -> [(layer: Int, volume: Float, isPlaying: Bool)]? {
        audioQueue.sync {
            musicTracks[key]?.enumerated().map {
                (layer: $0.offset, volume: $0.element.player.volume, isPlaying: $0.element.player.isPlaying)
            }
        }
    }

    /// Synchronous snapshot of crossfade state (for tests).
    func crossfadeState() -> (targetKey: String?, step: Int, outgoingGain: Float, incomingGain: Float) {
        audioQueue.sync {
            (targetKey: crossfadeTargetKey,
             step: crossfadeStep,
             outgoingGain: crossfadeGain(for: currentMusicKey),
             incomingGain: crossfadeTargetKey.map { crossfadeGain(for: $0) } ?? 0)
        }
    }

    /// Synchronously advance crossfade by one step (for .skipped mode tests).
    func advanceCrossfadeForTesting() {
        audioQueue.sync { stepCrossfade() }
    }

    /// Synchronously advance the bus ducker by `steps` ticks (for .skipped mode tests).
    func advanceBusDuckerForTesting(steps: Int) {
        precondition(steps >= 0, "steps must not be negative")
        audioQueue.sync {
            for _ in 0..<steps { stepBusDucker() }
        }
    }

    /// Synchronously advance the music intensity by `steps` ticks (for .skipped mode tests).
    func advanceMusicIntensityForTesting(steps: Int) {
        precondition(steps >= 0, "steps must not be negative")
        audioQueue.sync {
            for _ in 0..<steps { stepMusicIntensity() }
        }
    }

    /// The music intensity's current gain (for tests).
    var musicIntensityGainForTesting: Float {
        audioQueue.sync { musicIntensity.gain }
    }

    /// The ducker's current gain for `bus` (for tests).
    func busDuckGainForTesting(_ bus: AudioRouter.Bus) -> Float {
        audioQueue.sync { busDucker.gain(for: bus) }
    }

    /// True when every ducked bus is at unity and no trigger is recent (for tests).
    var isBusDuckerAtRestForTesting: Bool {
        audioQueue.sync { busDucker.isAtRest }
    }

    /// Whether the step ticker has work to do: a crossfade, a duck, a music
    /// intensity above rest or a fire loop in progress. Pure predicate; does not read whether a tick is queued (for tests).
    var stepTickerWantsToRunForTesting: Bool {
        audioQueue.sync { stepTickerWantsToRun }
    }

    var openMusicFileCountForTesting: Int {
        audioQueue.sync { openMusicFileCount }
    }

    var peakOpenMusicFileCountForTesting: Int {
        audioQueue.sync { peakOpenMusicFileCount }
    }

    /// Applied cue keys, oldest first, bounded to the last 64.
    var musicChangeLogForTesting: [String] {
        audioQueue.sync { musicChangeLog }
    }

    /// Host start time of each started layer of a live track.
    func musicStartTimesForTesting(key: String) -> [UInt64] {
        audioQueue.sync { musicTracks[key]?.compactMap(\.startHostTime) ?? [] }
    }

    /// Waits for every cue, bed and volume change submitted so far.
    func flushMusicForTesting() {
        audioQueue.sync {}
    }

    /// The bed in place, its player's volume and the segments its stream ever
    /// scheduled.
    var ambienceBedStateForTesting: (key: String?, volume: Float, scheduledSegments: Int) {
        audioQueue.sync {
            (key: currentBedKey, volume: bedPlayer.volume,
             scheduledSegments: bedStream?.scheduledSegmentCountForTesting ?? 0)
        }
    }

    /// The region of the file the bed's stream loops.
    var ambienceBedRegionForTesting: MusicLoopRegion? {
        audioQueue.sync { bedStream?.region }
    }

    /// Receives each bed start, switch and stop line.
    func setBedLogSinkForTesting(_ sink: @escaping @Sendable (String) -> Void) {
        audioQueue.sync { bedLogSink = sink }
    }

    /// Receives each stinger start, replace, end, error and unavailable line.
    func setStingerLogSinkForTesting(_ sink: @escaping @Sendable (String) -> Void) {
        audioQueue.sync { stingerLogSink = sink }
    }

    /// The playing stinger's key, its player's volume and whether the player
    /// plays; nil while no stinger plays.
    func stingerStateForTesting() -> (key: String, volume: Float, isPlaying: Bool)? {
        audioQueue.sync {
            stinger.map { (key: $0.key, volume: stingerPlayer.volume, isPlaying: stingerPlayer.isPlaying) }
        }
    }

    var stingerPlayerNodeForTesting: AVAudioPlayerNode { stingerPlayer }

    /// Synchronously advance the fire loop's hold and fade by `steps` ticks (for .skipped mode tests).
    func advanceFireLoopForTesting(steps: Int) {
        precondition(steps >= 0, "steps must not be negative")
        audioQueue.sync {
            for _ in 0..<steps { stepFireLoop() }
        }
    }

    /// The live fire loop's player volume and pan, the segments its stream ever
    /// scheduled and whether the player plays; nil while no loop is live.
    var fireLoopStateForTesting: (volume: Float, pan: Float, scheduledSegments: Int, isPlaying: Bool)? {
        audioQueue.sync {
            fireLoop.map {
                (volume: fireLoopPlayer.volume, pan: fireLoopPlayer.pan,
                 scheduledSegments: $0.stream.scheduledSegmentCountForTesting,
                 isPlaying: fireLoopPlayer.isPlaying)
            }
        }
    }

    var fireLoopPlayerNodeForTesting: AVAudioPlayerNode { fireLoopPlayer }

    /// Receives each fire loop start, stop and unavailable line.
    func setFireLoopLogSinkForTesting(_ sink: @escaping @Sendable (String) -> Void) {
        audioQueue.sync { fireLoopLogSink = sink }
    }

    /// Ends the playing stinger through the path its playback completion takes.
    func finishStingerForTesting() {
        audioQueue.sync {
            if let stinger { stingerDidEnd(stinger) }
        }
    }

    /// The current, requested and crossfade target music cue keys.
    func musicCueKeysForTesting() -> (current: String, requested: String, crossfadeTarget: String?) {
        audioQueue.sync { (current: currentMusicKey, requested: requestedMusicCue.key, crossfadeTarget: crossfadeTargetKey) }
    }

    /// Runs the interruption transitions synchronously, without a notification.
    func simulateInterruptionForTesting(began: Bool) {
        guard engineStartMode == .real || engineStartMode == .skipped else { return }
        audioQueue.sync {
            if began {
                pauseForInterruption()
            } else {
                resumeAfterInterruption()
            }
        }
    }

    // MARK: - Music

    /// Crossfades to `cue` over 120 steps (2 s). Safe on any thread; files are
    /// opened on audioQueue.
    func setMusicCue(_ cue: MusicCue) {
        guard engineStartMode != .disabled else { return }
        audioQueue.async { [weak self] in self?.applyMusicCue(cue) }
    }

    /// Re-reads the music volume from the router and applies it to the live
    /// tracks, the bed and the stinger, and the SFX volume to the fire loop.
    func refreshMusicVolume() {
        audioQueue.async { [weak self] in
            guard let self else { return }
            self.lastKnownMusicVolume = self.router.effectiveVolume(for: .ambientBed)
            self.applyCrossfadeGains()
            self.applyBedVolume()
            self.stingerPlayer.volume = self.lastKnownMusicVolume
            self.applyFireLoopOutput()
        }
    }

    // MARK: - Stingers

    /// Plays the stinger `key` (a source key such as "sting/death") once over
    /// the music, which stays ducked until it ends; a later call replaces it.
    /// Safe on any thread; the file is opened on audioQueue. `.disabled` and
    /// `.deterministic` engines ignore it.
    func playStinger(_ key: String) {
        guard engineStartMode == .real || engineStartMode == .skipped else { return }
        audioQueue.async { [weak self] in self?.applyStinger(key) }
    }

    // MARK: - Ambience

    /// Loops the bed of the biome `biomeSlug` in place of the current one; nil
    /// stops it. Safe on any thread; the file is opened on audioQueue.
    func setAmbienceBed(_ biomeSlug: String?) {
        guard engineStartMode != .disabled else { return }
        let key = biomeSlug.map { "ambientBed-\($0)" }
        audioQueue.async { [weak self] in self?.applyAmbienceBed(key) }
    }

    // MARK: - Private

    func drainPending() {
        let items: [PendingItem]
        pendingLock.lock()
        // When the test-only drain switch is off, leave the queue untouched and
        // emit nothing (tests inspect the queue, then re-enable and drain once).
        // Exception: .deterministic mode always drains (used by renderDeterministicBuffer).
        guard drainEnabled || engineStartMode == .deterministic else {
            pendingLock.unlock()
            return
        }
        items = pending
        pending.removeAll(keepingCapacity: true)
        pendingLock.unlock()
        guard !items.isEmpty else { return }

        // Increment tick counter once per non-empty batch (audioQueue only).
        _drainTick &+= 1
        let batchTick = _drainTick

        switch engineStartMode {
        case .disabled:
            return
        case .skipped:
            // Hardware-free: run VoiceAllocator to assign voiceIndex per item,
            // forward captured triples to the injectable sink, and emit
            // MixerTrace (with voiceIndex) via mixerSink.
            // AmbientBed/ambientStop items are NOT allocated a pool voice;
            // voiceIndex stays nil for them.
            // Per-batch release policy for deterministic occupancy: voices
            // allocated in .skipped mode have no real playback lifetime, so
            // release them all after the batch drains. This keeps the pool
            // deterministic across repeated batches.
            var allocatedVoiceIndices: [Int] = []

            // In .skipped mode, configure the mixer graph and start the engine so
            // tests can inspect graph state just like .real mode. Both come before
            // the items: the fire loop starts only on a running engine.
            configureGraphIfNeeded()
            startIfNeeded()
            let fireLoopStarter = handleFireContacts(in: items)

            for (index, item) in items.enumerated() {
                // Emit MixerTrace for ALL events (including ambientBed/ambientStop
                // which have voiceIndex = nil since they don't use pool voices).
                let allocation: VoiceAllocator.VoiceAllocation?
                if item.soundID == .ambientBed || item.soundID == .ambientStop {
                    allocation = nil
                    if item.soundID == .ambientStop { resetMusicIntensity() }
                } else {
                    if fireLoop != nil, item.soundKey == SoundCatalog.fireLoopKey, index != fireLoopStarter { continue }
                    guard passesRetriggerCooldown(item) else { continue }
                    _ = pickTake(for: item)

                    // Allocate a voice via VoiceAllocator.
                    let request = VoiceAllocator.VoiceRequest(
                        soundID: item.soundID,
                        bus: item.soundID.bus,
                        priority: item.soundID.priority,
                        tick: item.tick
                    )
                    allocation = voiceAllocator.allocate(request)
                    if let allocation {
                        allocatedVoiceIndices.append(allocation.voiceIndex)
                    }
                    // Unlike `.real`, which drops an item whose sound is not
                    // loaded (`pickTake` returns nil) before it allocates, this
                    // mode notes the trigger whenever a voice is allocated: an
                    // unloaded explosion ducks here and not in `.real`.
                    if allocation != nil && item.soundID.triggersDucking {
                        busDucker.noteTrigger()
                    }
                    if allocation != nil { _ = addMusicIntensity(for: item.soundID) }
                }
                router.sink?(item.soundID, item.volume, item.pan)

                // Emit MixerTrace with voiceIndex from allocation (nil for ambient).
                let trace = MixerTrace(
                    soundID: item.soundID,
                    bus: item.soundID.bus,
                    priority: item.soundID.priority,
                    voiceIndex: allocation?.voiceIndex,
                    tick: batchTick,
                    duckGain: busDucker.gain(for: item.soundID.bus),
                    effectiveVolume: item.volume,
                    rate: item.rate
                )
                mixerSinkLock.withLock { _mixerSink?(trace) }
            }

            // Release all voices allocated during this batch for deterministic
            // per-batch occupancy in .skipped mode.
            for voiceIndex in allocatedVoiceIndices {
                voiceAllocator.release(voiceIndex)
            }

            applyBusDuckGains()
        case .deterministic:
            // Hardware-free mix: no graph, no engine, no VoiceAllocator. Each
            // item that passes the retrigger cooldown is mixed in full at an
            // offset derived from its event tick, never from the batch, so
            // batching on audioQueue cannot change the buffer.
            // Capture provider and listener once so occlusion is consistent
            // across the batch and matches replay verification.
            let provider = worldProvider
            let listener = listenerPosition
            for item in items {
                switch item.soundID {
                case .ambientBed, .ambientStop:
                    // Looping music is not rendered; report it only.
                    router.deterministicSink?(item.soundID, item.volume, item.pan, item.tick, item.rate)
                default:
                    guard passesRetriggerCooldown(item) else { continue }
                    guard let buffer = pickTake(for: item) else {
                        preconditionFailure("AudioEngine.deterministic: \(item.soundID) at tick \(item.tick) has no take")
                    }
                    // Apply occlusion gain for non-ambient items with positive volume.
                    // In .deterministic mode: spatial gain computed at play time; occlusion and
                    // maxDistance enforced at drain time using drain-time listener and provider.
                    // nil provider → 1.0 occlusion gain. MaxDistance cutoff applies regardless of provider.
                    // Fallback listener to eventPos if nil (same-cell → distance 0, no cutoff, occlusion 1.0).
                    var effectiveVolume = item.volume
                    if effectiveVolume > 0, let eventPos = item.position {
                        let listenerPos = listener ?? eventPos
                        // Enforce maxDistance bound at drain time (listener may have moved since play()).
                        let dx = Float(eventPos.x - listenerPos.x)
                        let dy = Float(eventPos.y - listenerPos.y)
                        let distance = hypotf(dx, dy)
                        if distance < SpatialAudio.maxDistance {
                            if let prov = provider {
                                effectiveVolume *= SpatialAudio.occlusionGain(eventPos: eventPos,
                                                                              listenerPos: listenerPos) {
                                    prov.material(at: $0)
                                }
                            }
                            // nil provider → 1.0 occlusion gain (no multiplication)
                        } else {
                            effectiveVolume = 0
                        }
                    }
                    // Resample at the combined Doppler × vocal rate before mixing so the
                    // rendered output reflects the rate (rate == 1.0 returns the same buffer).
                    // In test mode, forcedRate overrides the per-event rate.
                    let forcedRateVal = deterministicForcedRate
                    let rate: Float
                    if let forced = forcedRateVal {
                        rate = forced
                    } else {
                        rate = item.rate
                    }
                    guard let playedBuffer = playbackBuffer(buffer, rate: rate) else {
                        preconditionFailure("AudioEngine.deterministic: \(item.soundID) at tick \(item.tick) cannot resample at rate \(rate)")
                    }
                    mixDeterministic(item, take: playedBuffer, rate: rate, volume: effectiveVolume)
                    // Report the actual rate used for resampling (forced rate if set).
                    router.deterministicSink?(item.soundID, effectiveVolume, item.pan, item.tick, rate)
                }
            }
        case .real:
            guard !failed else { return }
            configureGraphIfNeeded()
            startIfNeeded()
            guard isOutputRunning else { return }

            var triggered = false
            var intensityRaised = false
            let fireLoopStarter = handleFireContacts(in: items)
            for (index, item) in items.enumerated() {
                switch item.soundID {
                case .ambientBed:
                    continue // the host drives setMusicCue and setAmbienceBed
                case .ambientStop:
                    resetMusicIntensity()
                    continue // the host drives setMusicCue and setAmbienceBed
                default:
                    if fireLoop != nil, item.soundKey == SoundCatalog.fireLoopKey, index != fireLoopStarter { continue }
                    guard passesRetriggerCooldown(item),
                          let buffer = pickTake(for: item) else { continue }

                    // Non-ambient items: allocate voice and schedule via pool.
                    let request = VoiceAllocator.VoiceRequest(
                        soundID: item.soundID,
                        bus: item.soundID.bus,
                        priority: item.soundID.priority,
                        tick: item.tick
                    )
                    guard schedule(request, rate: item.rate, volume: item.volume, pan: item.pan, buffer: buffer) else {
                        continue
                    }
                    if item.soundID.triggersDucking {
                        busDucker.noteTrigger()
                        triggered = true
                    }
                    if addMusicIntensity(for: item.soundID) { intensityRaised = true }
                }
            }
            if triggered { applyBusDuckGains() }
            if triggered || intensityRaised { scheduleStepTick() }
        }
    }

    /// The take an item that passed the cooldown plays; nil when its sound is
    /// not loaded, which leaves the picker untouched. Called ONLY on audioQueue.
    private func pickTake(for item: PendingItem) -> AVAudioPCMBuffer? {
        guard let sound = item.sound, let key = item.soundKey else { return nil }
        let index = takePicker.next(key: key, count: sound.takes.count)
        if lastPickedTakes.updateValue(index, forKey: key) == nil {
            Logger.audio.info("sfx first play \(key) take \(index)")
        }
        return sound.takes[index]
    }

    /// The buffer a pooled voice (`.real`) or the deterministic mix
    /// (`.deterministic`) plays for `buffer` at pitch `rate`:
    /// the same instance at exactly 1.0, otherwise a resampled copy, or nil
    /// when `AudioRateResampler` rejects the input. Records `rate` in the
    /// playback rate log. Called ONLY on audioQueue.
    internal func playbackBuffer(_ buffer: AVAudioPCMBuffer, rate: Float) -> AVAudioPCMBuffer? {
        playbackRateLog[playbackBufferRequestCount % Self.playbackRateLogCapacity] = rate
        playbackBufferRequestCount += 1
        if rate == 1.0 { return buffer }
        let resampled = AudioRateResampler.resample(buffer, rate: rate)
        if resampled != nil { resampledBufferCount += 1 }
        return resampled
    }

    /// Adds `take` resampled by `item.rate` (channel 0, times `volume`) into the
    /// deterministic mix at `(item.tick - firstTick) * deterministicSamplesPerTick`,
    /// where `firstTick` is the tick of the first item ever mixed. The shifted
    /// length is `max(1, floor(frames / rate))` frames; a rate of exactly 1.0
    /// mixes the take unmodified, and a silenced event (volume 0) still mixes
    /// 0 over the shifted length. A take of zero frames at a rate other than
    /// 1.0 cannot be resampled and is a precondition failure (no shipped take
    /// is empty). The storage doubles until the item fits; earlier samples are
    /// kept and the new region is zero. An item older than the first mixed tick
    /// would need a negative offset and is a precondition failure. Called ONLY
    /// on audioQueue.
    ///
    /// - Parameter take: The already-resampled buffer (resampled at `rate` by the caller).
    /// - Parameter rate: The rate that was used to resample `take` (for logging/precondition).
    private func mixDeterministic(_ item: PendingItem, take: AVAudioPCMBuffer, rate: Float, volume: Float) {
        guard take.format.commonFormat == .pcmFormatFloat32,
              take.format.channelCount >= 1,
              take.format.sampleRate == bufferFormat.sampleRate else {
            preconditionFailure("AudioEngine.deterministic: \(item.soundID) buffer is not float32 PCM at \(bufferFormat.sampleRate) Hz (format \(take.format))")
        }
        guard let channels = take.floatChannelData else {
            preconditionFailure("AudioEngine.deterministic: \(item.soundID) at tick \(item.tick) has no float channel data")
        }
        let firstTick = deterministicFirstTick ?? item.tick
        deterministicFirstTick = firstTick
        guard item.tick >= firstTick else {
            preconditionFailure("AudioEngine.deterministic: \(item.soundID) at tick \(item.tick) precedes the first mixed tick \(firstTick); ticks must not run backwards within one engine")
        }
        let offset = Int(item.tick - firstTick) * deterministicSamplesPerTick
        let frames = Int(take.frameLength)
        let end = offset + frames

        if end > deterministicSamples.count {
            var capacity = max(deterministicSamples.count, Self.deterministicInitialCapacity)
            while capacity < end { capacity *= 2 }
            deterministicSamples.append(contentsOf: repeatElement(0, count: capacity - deterministicSamples.count))
        }

        let samples = channels[0]
        deterministicSamples.withUnsafeMutableBufferPointer { destination in
            for index in 0..<frames {
                destination[offset + index] += samples[index] * volume
            }
        }
        deterministicLastWrittenFrame = max(deterministicLastWrittenFrame, end)
    }

    /// Drains pending events on audioQueue and returns a copy of the
    /// deterministic mix as a new float32 44.1 kHz mono buffer whose
    /// `frameLength` is the last written frame (0 if nothing was mixed).
    /// Returns `nil` outside `.deterministic` mode.
    ///
    /// - Parameter forcedRate: If non-nil, overrides the per-event combined rate
    ///   (Doppler × vocal) for all events during resampling. Used by tests to
    ///   render the same event sequence at a fixed rate (e.g., 1.0) and compare
    ///   against the varied-rate render.
    func renderDeterministicBuffer(forcedRate: Float? = nil) -> AVAudioPCMBuffer? {
        guard engineStartMode == .deterministic else { return nil }
        return audioQueue.sync {
            deterministicForcedRate = forcedRate
            defer { deterministicForcedRate = nil }
            drainPending()
            let frameCount = deterministicLastWrittenFrame
            guard let buffer = AVAudioPCMBuffer(pcmFormat: bufferFormat,
                                                frameCapacity: AVAudioFrameCount(max(frameCount, 1))) else {
                preconditionFailure("AudioEngine.deterministic: cannot allocate a \(frameCount)-frame render buffer")
            }
            buffer.frameLength = AVAudioFrameCount(frameCount)
            if frameCount > 0 {
                let destination = buffer.floatChannelData![0]
                deterministicSamples.withUnsafeBufferPointer { source in
                    destination.update(from: source.baseAddress!, count: frameCount)
                }
            }
            return buffer
        }
    }

    /// Retrigger cooldown per catalog key and 16x16 bucket, measured in event
    /// ticks: records and accepts `item` unless the same key played less than
    /// its `retriggerTicks` before it. A tick earlier than the recorded one
    /// means the ticks restarted (a new run on this engine), so the item plays.
    /// The table is cleared when it exceeds 4096 keys. Called ONLY on audioQueue.
    private func passesRetriggerCooldown(_ item: PendingItem) -> Bool {
        let key = item.soundKey ?? "\(item.soundID)"
        let window = item.soundKey.flatMap { soundCatalog.sounds[$0]?.retriggerTicks }
            ?? SoundCatalog.defaultRetriggerTicks
        let cooldownKey = "\(key)|\(bucketKey(for: item.position))"
        if let lastTick = lastPlayTickByKeyBucket[cooldownKey],
           item.tick >= lastTick, item.tick - lastTick < window {
            return false
        }
        if lastPlayTickByKeyBucket.count > 4096 {
            lastPlayTickByKeyBucket.removeAll(keepingCapacity: true)
        }
        lastPlayTickByKeyBucket[cooldownKey] = item.tick
        return true
    }

    /// Bucket key for 16x16 cell buckets
    private func bucketKey(for position: CellPosition?) -> String {
        guard let pos = position else { return "none" }
        let bx = pos.x >> 4  // divide by 16, floor for negative
        let by = pos.y >> 4
        return "\(bx)|\(by)"
    }

    /// Schedules `buffer` on a pooled voice. False when the request is dropped:
    /// the buffer cannot be resampled or the pool is exhausted.
    private func schedule(_ request: VoiceAllocator.VoiceRequest, rate: Float, volume: Float, pan: Float, buffer: AVAudioPCMBuffer) -> Bool {
        // Choose the buffer before allocating: a failure after allocating would
        // release a stolen slot whose player is still sounding.
        guard let playable = playbackBuffer(buffer, rate: rate) else {
            assertionFailure("AudioEngine: cannot resample \(request.soundID) at rate \(rate)")
            return false
        }
        // A nil allocation drops the request (pool exhausted).
        guard let allocation = voiceAllocator.allocate(request) else { return false }
        let voiceIndex = allocation.voiceIndex
        let player = voicePool[voiceIndex]
        // Cut the old sound before the node is reconnected or changes volume or
        // pan. The completion this fires is stale. Stopping on audioQueue is
        // safe because the completion handler only dispatches async.
        switch allocation.schedulingMode {
        case .interrupt: player.stop()
        case .queue: break
        }

        // Ensure the node is connected to the right bus mixer.
        let targetMixer: AVAudioMixerNode?
        switch request.bus {
        case .sfx: targetMixer = sfxMixer
        case .ambient: targetMixer = ambientMixer
        case .music: targetMixer = musicMixer
        case .voice: targetMixer = voiceMixer
        }

        if voiceBusMap[voiceIndex] != request.bus, let targetMixer {
            // Disconnect from previous bus (if any) and connect to target bus.
            engine.disconnectNodeOutput(player, bus: 0)
            engine.connect(player, to: targetMixer, format: bufferFormat)
            voiceBusMap[voiceIndex] = request.bus
        }

        // Apply captured effective volume and pan immediately before scheduling.
        // Per-player volume/pan keeps each event's gain/pan independent even when
        // voice nodes are reused across plays.
        player.volume = volume
        player.pan = pan
        let options: AVAudioPlayerNodeBufferOptions = []
        let generation = allocation.generation
        player.scheduleBuffer(playable, at: nil, options: options) { [weak self] in
            guard let self else { return }
            // Release the voice back to the allocator on the audio queue
            // when the buffer finishes playing, unless a newer sound holds it.
            // This keeps the pool from monotonically filling and enables reuse.
            self.audioQueue.async { [weak self] in
                guard let self else { return }
                if !self.voiceAllocator.release(voiceIndex, generation: generation) {
                    self.ignoredVoiceReleaseCount += 1
                }
            }
        }
        if !player.isPlaying {
            player.play()
        }
        return true
    }

    private func mixerFor(_ soundID: AudioRouter.SoundID) -> AVAudioMixerNode? {
        switch soundID.bus {
        case .sfx: return sfxMixer
        case .ambient: return ambientMixer
        case .music: return musicMixer
        case .voice: return voiceMixer
        }
    }

    /// Every live track's files plus the playing stinger's.
    private var openMusicFileCount: Int {
        musicTracks.values.reduce(0) { $0 + $1.count } + (stinger == nil ? 0 : 1)
    }

    private func applyMusicCue(_ cue: MusicCue) {
        requestedMusicCue = cue
        let effectiveKey = crossfadeTargetKey ?? currentMusicKey
        if engineStartMode != .deterministic {
            configureGraphIfNeeded()
            if !isInterrupted { startIfNeeded() }
        }
        // Music is not rendered, or the engine cannot run: record the cue only.
        guard engineStartMode != .deterministic, !failed else {
            guard cue.key != effectiveKey else { return }
            crossfadeTargetKey = nil
            currentMusicKey = cue.key
            logMusicChange(cue.key)
            return
        }

        lastKnownMusicVolume = router.effectiveVolume(for: .ambientBed)
        guard cue.key != effectiveKey else {
            applyCrossfadeGains()
            return
        }

        var openedTrack: MusicTrack?
        if cue.key != MusicCue.silenceKey && musicTracks[cue.key] == nil {
            makeRoomForMusicFiles(cue.layerAsset == nil ? 1 : 2)
            guard let track = openMusicTrack(for: cue) else {
                applyMusicCue(.silence)
                return
            }
            musicTracks[cue.key] = track
            peakOpenMusicFileCount = max(peakOpenMusicFileCount, openMusicFileCount)
            openedTrack = track
        }

        crossfadeStartGains = Dictionary(uniqueKeysWithValues: musicTracks.keys.map { ($0, crossfadeGain(for: $0)) })
        crossfadeTargetKey = cue.key
        crossfadeStep = 0
        // Gains first: a new player is at full volume until then.
        applyCrossfadeGains()
        if let openedTrack, isOutputRunning, !failed, !isInterrupted {
            startMusicTrack(openedTrack)
        }
        logMusicChange(cue.key)
        scheduleStepTick()
    }

    /// Drops the quietest live tracks other than `sparing` until `fileCount`
    /// more files stay within the cap. The stinger is never dropped.
    private func makeRoomForMusicFiles(_ fileCount: Int, sparing: String? = nil) {
        while openMusicFileCount + fileCount > Self.openMusicFileCap,
              let quietest = musicTracks.keys.filter({ $0 != sparing })
                  .min(by: { crossfadeGain(for: $0) < crossfadeGain(for: $1) }) {
            removeMusicTrack(quietest)
            if quietest == currentMusicKey { currentMusicKey = MusicCue.silenceKey }
        }
    }

    /// Opens the files of a non-silent cue and connects one stream per layer.
    /// Nil, with one error logged and nothing left open, when any layer cannot
    /// be resolved.
    private func openMusicTrack(for cue: MusicCue) -> MusicTrack? {
        guard let baseAsset = cue.baseAsset else {
            Logger.audio.error("Music cue '\(cue.key)' names no base asset")
            return nil
        }
        var sources: [(file: AVAudioFile, region: MusicLoopRegion)] = []
        for asset in [baseAsset] + (cue.layerAsset.map { [$0] } ?? []) {
            guard let region = musicLoops[asset], let url = assetLoader.url(forResource: "\(asset).m4a") else {
                Logger.audio.error("No music file or loop region for '\(asset)' (cue \(cue.key))")
                return nil
            }
            do {
                sources.append((try AVAudioFile(forReading: url), region))
            } catch {
                Logger.audio.error("Cannot open music '\(asset)' (cue \(cue.key)): \(error.localizedDescription)")
                return nil
            }
        }
        return sources.map { source in
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: musicMixer, format: source.file.processingFormat)
            return MusicStream(file: source.file, region: source.region, player: player, queue: audioQueue)
        }
    }

    /// (Re)starts every layer from the region start at one shared host time.
    private func startMusicTrack(_ track: MusicTrack) {
        track.forEach { $0.stop() }
        let time = AVAudioTime(hostTime: mach_absolute_time() + AVAudioTime.hostTime(forSeconds: 0.05))
        track.forEach { $0.start(at: time) }
    }

    private func removeMusicTrack(_ key: String) {
        guard let track = musicTracks.removeValue(forKey: key) else { return }
        for stream in track {
            stream.stop()
            engine.detach(stream.player)
        }
        crossfadeStartGains[key] = nil
    }

    private func logMusicChange(_ key: String) {
        Logger.audio.info("music -> \(key)")
        musicChangeLog.append(key)
        if musicChangeLog.count > Self.musicChangeLogCapacity {
            musicChangeLog.removeFirst()
        }
    }

    /// True while a crossfade, a duck, a music intensity above rest or a fire
    /// loop is in progress, so the step ticker must keep running.
    private var stepTickerWantsToRun: Bool {
        crossfadeTargetKey != nil || !busDucker.isAtRest || !musicIntensity.isAtRest || fireLoop != nil
    }

    /// Schedule the next step tick on audioQueue (real mode only). One chain
    /// serves the crossfade, the bus ducker, the music intensity and the fire
    /// loop; it ends when none has work.
    private func scheduleStepTick() {
        guard engineStartMode == .real, !stepTickPending, stepTickerWantsToRun else { return }
        stepTickPending = true
        audioQueue.asyncAfter(deadline: .now() + stepTickInterval) { [weak self] in
            self?.stepTickPending = false
            self?.runStepTick()
        }
    }

    /// Advance the music intensity, the crossfade, the bus ducker and the fire
    /// loop by one step (1/60 s). The intensity goes first so the crossfade's gain
    /// write in the same tick uses the new intensity. Called from the ticker on
    /// audioQueue.
    private func runStepTick() {
        stepMusicIntensity()
        stepCrossfade()
        stepBusDucker()
        stepFireLoop()
        scheduleStepTick()
    }

    /// Adds the sound's contribution while a live music track has a layer 1;
    /// true when it added.
    private func addMusicIntensity(for soundID: AudioRouter.SoundID) -> Bool {
        let contribution = soundID.musicIntensityContribution
        guard contribution > 0, musicTracks.values.contains(where: { $0.count > 1 }) else { return false }
        musicIntensity.add(contribution)
        return true
    }

    /// Drops the music intensity to rest and cuts layer 1 to silence.
    private func resetMusicIntensity() {
        musicIntensity = MusicIntensity()
        applyCrossfadeGains()
    }

    /// Steps the music intensity and writes the layer gains only on a step that
    /// moved the gain: nothing during the hold or at rest.
    private func stepMusicIntensity() {
        let before = musicIntensity.gainUnits
        musicIntensity.step()
        if musicIntensity.gainUnits != before {
            applyCrossfadeGains()
        }
    }

    /// Steps the ducker and writes its gains to the bus mixers, unless it was
    /// and stays at rest.
    private func stepBusDucker() {
        let wasAtRest = busDucker.isAtRest
        busDucker.step()
        if !wasAtRest || !busDucker.isAtRest {
            applyBusDuckGains()
        }
    }

    /// Writes the ducker's gains to the music, ambient and voice bus mixers.
    /// The sfx and master mixers are never touched.
    private func applyBusDuckGains() {
        guard graphConfigured else { return }
        musicMixer.outputVolume = busDucker.gain(for: .music)
        ambientMixer.outputVolume = busDucker.gain(for: .ambient)
        voiceMixer.outputVolume = busDucker.gain(for: .voice)
    }

    private func stepCrossfade() {
        guard crossfadeTargetKey != nil, crossfadeStep < crossfadeTotalSteps else { return }
        crossfadeStep += 1
        applyCrossfadeGains()
        if crossfadeStep >= crossfadeTotalSteps {
            completeCrossfade()
        }
    }

    /// Equal-power gain of a track at the current step. Fading tracks follow
    /// start·cos; the target adds sin², so it rises from its own start gain to 1
    /// and the squared gains never sum above 1.
    private func crossfadeGain(for key: String) -> Float {
        let angle = Float(crossfadeStep) / Float(crossfadeTotalSteps) * .pi / 2
        let fading = (crossfadeStartGains[key] ?? 0) * cos(angle)
        let rising = key == crossfadeTargetKey ? sin(angle) : 0
        return (fading * fading + rising * rising).squareRoot()
    }

    /// Apply the crossfade gains to every track: the base layer at the music
    /// volume times its crossfade gain, layer1 at that times the music intensity.
    private func applyCrossfadeGains() {
        let layerGain = musicIntensity.gain
        for (key, track) in musicTracks {
            let volume = lastKnownMusicVolume * crossfadeGain(for: key)
            for (layer, stream) in track.enumerated() {
                stream.player.volume = layer == 0 ? volume : volume * layerGain
            }
        }
    }

    /// Complete the crossfade: drop every other track and make the target current.
    private func completeCrossfade() {
        guard let target = crossfadeTargetKey else { return }
        for key in Array(musicTracks.keys) where key != target {
            removeMusicTrack(key)
        }
        currentMusicKey = target
        crossfadeTargetKey = nil
        crossfadeStartGains = musicTracks[target] == nil ? [:] : [target: 1.0]
        crossfadeStep = 0
        applyCrossfadeGains()
    }

    private func applyAmbienceBed(_ key: String?) {
        requestedBedKey = key
        if engineStartMode != .deterministic {
            configureGraphIfNeeded()
            if !isInterrupted { startIfNeeded() }
        }
        // Beds are not rendered, or the engine cannot run: record the key only.
        guard engineStartMode != .deterministic, !failed else {
            guard key != currentBedKey else { return }
            logBedChange(from: currentBedKey, to: key)
            currentBedKey = key
            return
        }

        lastKnownMusicVolume = router.effectiveVolume(for: .ambientBed)
        guard key != currentBedKey else {
            applyBedVolume()
            return
        }

        let previousKey = currentBedKey
        bedStream?.stop()
        bedStream = nil
        currentBedKey = key.flatMap { openBed($0) ? $0 : nil }
        // Volume first: a new player is at full volume until then.
        applyBedVolume()
        if isOutputRunning, !isInterrupted { startBedIfLoaded() }
        logBedChange(from: previousKey, to: currentBedKey)
    }

    /// Opens `key`'s file and makes `bedStream` loop its region on `bedPlayer`.
    /// False, with one line logged, when the key has no bed that can play.
    private func openBed(_ key: String) -> Bool {
        guard let bed = soundCatalog.beds[key], let url = assetLoader.url(forResource: bed.resource) else {
            reportSilentKey(key)
            return false
        }
        do {
            let file = try AVAudioFile(forReading: url)
            guard bed.region.startFrame + AVAudioFramePosition(bed.region.frameCount) <= file.length else {
                Logger.audio.error("Bed '\(key)': the loop region ends past the file")
                return false
            }
            if bedFormat != file.processingFormat {
                engine.disconnectNodeOutput(bedPlayer)
                engine.connect(bedPlayer, to: ambientMixer, format: file.processingFormat)
                bedFormat = file.processingFormat
            }
            bedStream = MusicStream(file: file, region: bed.region, player: bedPlayer, queue: audioQueue)
            return true
        } catch {
            Logger.audio.error("Cannot open bed '\(key)': \(error.localizedDescription)")
            return false
        }
    }

    /// (Re)starts the bed from the region start. The engine must be running.
    private func startBedIfLoaded() {
        guard let bedStream else { return }
        bedStream.stop()
        bedStream.start(at: nil)
    }

    private func applyBedVolume() {
        guard let gain = currentBedKey.flatMap({ soundCatalog.beds[$0]?.gain }) else { return }
        bedPlayer.volume = lastKnownMusicVolume * gain
    }

    private func logBedChange(from previousKey: String?, to key: String?) {
        let line: String
        switch (previousKey, key) {
        case (nil, let key?): line = "bed start \(key)"
        case (_?, let key?): line = "bed switch \(key)"
        case (let previousKey?, nil): line = "bed stop \(previousKey)"
        case (nil, nil): return
        }
        Logger.audio.info(line)
        bedLogSink?(line)
    }

    // MARK: - Fire loop

    /// Attaches `fireLoopPlayer`, opens the catalog's fire loop and connects the
    /// player to `sfxMixer` in the file's format. Any failure logs one line and
    /// leaves `fireLoopSource` nil, so fire keeps playing the ignite sound.
    private func openFireLoopSource() {
        engine.attach(fireLoopPlayer)
        guard let loop = soundCatalog.loops[SoundCatalog.fireLoopKey] else {
            reportFireLoopUnavailable("the manifest has no loop")
            return
        }
        guard let url = assetLoader.url(forResource: loop.resource) else {
            reportFireLoopUnavailable("\(loop.resource) is missing")
            return
        }
        do {
            let file = try AVAudioFile(forReading: url)
            guard loop.region.startFrame <= file.length,
                  Int64(loop.region.frameCount) <= file.length - loop.region.startFrame else {
                reportFireLoopUnavailable("the loop region ends past \(loop.resource)")
                return
            }
            engine.connect(fireLoopPlayer, to: sfxMixer, format: file.processingFormat)
            fireLoopSource = FireLoopSource(file: file, region: loop.region, gain: loop.gain)
        } catch {
            reportFireLoopUnavailable(error.localizedDescription)
        }
    }

    private func reportFireLoopUnavailable(_ reason: String) {
        let line = "fire loop unavailable: \(reason)"
        Logger.audio.error(line)
        fireLoopLogSink?(line)
    }

    /// The loop's look at one drained batch, before the retrigger cooldown: the
    /// loudest audible fire contact refreshes a live loop, or starts one when
    /// the loop can play. Returns the index of the contact that started it, the
    /// only fire contact of the batch that may then play the ignite sound.
    private func handleFireContacts(in items: [PendingItem]) -> Int? {
        var loudest: Int?
        for (index, item) in items.enumerated()
        where item.soundKey == SoundCatalog.fireLoopKey && item.level > 0 {
            if let loudest, items[loudest].level >= item.level { continue }
            loudest = index
        }
        guard let loudest else { return nil }
        let contact = items[loudest]
        if fireLoop != nil {
            fireLoop?.level.noteContact(level: contact.level, pan: contact.pan)
            return nil
        }
        guard let fireLoopSource, isOutputRunning, !failed, !isInterrupted else { return nil }
        startFireLoop(source: fireLoopSource, level: contact.level, pan: contact.pan)
        return loudest
    }

    /// Starts the loop from the region start. The engine must be running.
    private func startFireLoop(source: FireLoopSource, level: Float, pan: Float) {
        let stream = MusicStream(file: source.file, region: source.region, player: fireLoopPlayer, queue: audioQueue)
        fireLoop = FireLoop(stream: stream, level: FireLoopLevel(level: level, pan: pan))
        // Volume first: the player still has the last loop's volume until then.
        applyFireLoopOutput()
        stream.start(at: nil)
        logFireLoop("fire loop start")
        scheduleStepTick()
    }

    private func stepFireLoop() {
        guard var loop = fireLoop else { return }
        loop.level.step()
        fireLoop = loop
        if loop.level.isFinished {
            closeFireLoop()
        } else {
            applyFireLoopOutput()
        }
    }

    private func applyFireLoopOutput() {
        guard let fireLoop, let fireLoopSource else { return }
        fireLoopPlayer.volume = router.effectiveVolume(for: .materialContact) * fireLoopSource.gain * fireLoop.level.gain
        fireLoopPlayer.pan = fireLoop.level.pan
    }

    private func closeFireLoop() {
        guard let loop = fireLoop else { return }
        loop.stream.stop()
        fireLoop = nil
        logFireLoop("fire loop stop")
    }

    private func logFireLoop(_ line: String) {
        Logger.audio.info(line)
        fireLoopLogSink?(line)
    }

    /// Opens `key`'s stinger file in place of the playing one and plays it once
    /// on `stingerPlayer`, holding the music duck for the file's length. Writes
    /// no music cue state; making room may drop the outgoing crossfade track.
    private func applyStinger(_ key: String) {
        guard let resource = soundCatalog.stingers[key]?.resource,
              let url = assetLoader.url(forResource: "\(resource).m4a") else {
            reportStingerError(key)
            return
        }
        configureGraphIfNeeded()
        if !isInterrupted { startIfNeeded() }
        // The engine cannot play: open nothing and hold nothing.
        guard isOutputRunning, !failed, !isInterrupted else {
            let line = "stinger unavailable \(key)"
            Logger.audio.error(line)
            stingerLogSink?(line)
            return
        }

        lastKnownMusicVolume = router.effectiveVolume(for: .ambientBed)
        let replaced = stinger != nil
        closeStinger()
        makeRoomForMusicFiles(1, sparing: crossfadeTargetKey)
        let file: AVAudioFile
        do {
            file = try AVAudioFile(forReading: url)
        } catch {
            Logger.audio.error("Cannot open stinger '\(key)': \(error.localizedDescription)")
            reportStingerError(key)
            return
        }
        guard file.length > 0 else {
            reportStingerError(key)
            return
        }
        if stingerFormat != file.processingFormat {
            engine.disconnectNodeOutput(stingerPlayer)
            engine.connect(stingerPlayer, to: stingerMixer, format: file.processingFormat)
            stingerFormat = file.processingFormat
        }
        // Volume first: a new file plays at the player's volume at once.
        stingerPlayer.volume = lastKnownMusicVolume

        let stream = StingerStream(key: key, player: stingerPlayer, file: file, queue: audioQueue)
        stinger = stream
        peakOpenMusicFileCount = max(peakOpenMusicFileCount, openMusicFileCount)
        busDucker.noteMusicHold(steps: stream.holdSteps)
        applyBusDuckGains()
        scheduleStepTick()
        stream.start { [weak self] in self?.stingerDidEnd(stream) }
        logStinger(replaced ? "stinger replace \(key)" : "stinger start \(key)")
    }

    /// Playback of `stream` ended; a stream that was already replaced or
    /// closed is ignored.
    private func stingerDidEnd(_ stream: StingerStream) {
        guard stinger === stream else { return }
        closeStinger()
        logStinger("stinger end \(stream.key)")
    }

    /// Stops the playing stinger, if any, and ends the music hold. The player
    /// stays attached and connected.
    private func closeStinger() {
        stinger?.stop()
        stinger = nil
        busDucker.endMusicHold()
        applyBusDuckGains()
    }

    private func logStinger(_ line: String) {
        Logger.audio.info(line)
        stingerLogSink?(line)
    }

    /// One line per stinger key that had nothing to play.
    private func reportStingerError(_ key: String) {
        guard reportedStingerErrors.insert(key).inserted else { return }
        let line = "stinger error \(key)"
        Logger.audio.error(line)
        stingerLogSink?(line)
    }

    private func configureGraphIfNeeded() {
        guard !graphConfigured else { return }
        graphConfigured = true

        engine.attach(sfxMixer)
        engine.attach(ambientMixer)
        engine.attach(musicMixer)
        engine.attach(voiceMixer)
        engine.attach(stingerMixer)
        engine.attach(masterMixer)
        // Connected to ambientMixer by the first bed, in its file's format.
        engine.attach(bedPlayer)
        // Connected to stingerMixer by the first stinger, in its file's format.
        engine.attach(stingerPlayer)
        engine.connect(sfxMixer, to: masterMixer, format: busOutputFormat)
        engine.connect(ambientMixer, to: masterMixer, format: busOutputFormat)
        engine.connect(musicMixer, to: masterMixer, format: busOutputFormat)
        engine.connect(voiceMixer, to: masterMixer, format: busOutputFormat)
        engine.connect(stingerMixer, to: masterMixer, format: busOutputFormat)
        engine.connect(masterMixer, to: engine.mainMixerNode, format: busOutputFormat)
        // Hosted tests start the real output device; keep them quiet.
        if engineStartMode == .skipped {
            engine.mainMixerNode.outputVolume = 0
        }

        // Pre-attach all 128 voice pool nodes (connect to bus mixer on first use).
        voicePool = (0..<VoiceAllocator.voiceCount).map { _ in
            let node = AVAudioPlayerNode()
            engine.attach(node)
            return node
        }
        openFireLoopSource()
    }

    private func startIfNeeded() {
        guard !started, !failed else { return }
        do {
            try startOutputEngine()
            started = true
        } catch {
            started = false
            failed = true
            Logger.audio.error("AVAudioEngine start failed: \(error.localizedDescription)")
        }
    }

    /// The one call that starts `engine`; a forced test failure throws first.
    private func startOutputEngine() throws {
        if forcedEngineStartFailureCount > 0 {
            forcedEngineStartFailureCount -= 1
            throw ForcedEngineStartFailure()
        }
        try engine.start()
    }

    private func setupAudioSession() {
        #if os(iOS)
        do {
            try AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            Logger.audio.error("AVAudioSession setup failed: \(error.localizedDescription)")
        }
        #endif
    }

    /// Registered once per init in every mode; the handlers check the mode.
    private func registerLifecycleObservers() {
        lifecycleObservers.append(
            NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange,
                object: engine,
                queue: nil
            ) { [weak self] _ in
                self?.handleEngineConfigurationChange()
            })
        #if os(iOS)
        lifecycleObservers.append(
            NotificationCenter.default.addObserver(
                forName: AVAudioSession.interruptionNotification,
                object: nil,
                queue: nil
            ) { [weak self] note in
                self?.handleInterruptionNotification(note)
            })
        lifecycleObservers.append(
            NotificationCenter.default.addObserver(
                forName: AVAudioSession.routeChangeNotification,
                object: nil,
                queue: nil
            ) { [weak self] note in
                self?.handleRouteChangeNotification(note)
            })
        #elseif os(macOS)
        lifecycleObservers.append(
            NotificationCenter.default.addObserver(
                forName: NSApplication.didResignActiveNotification,
                object: nil,
                queue: nil
            ) { [weak self] _ in
                self?.handleAppResignActive()
            })
        lifecycleObservers.append(
            NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: nil
            ) { [weak self] _ in
                self?.handleAppBecameActive()
            })
        #endif
    }

    #if os(iOS)
    // Called on main thread (notification center queue); only dispatches to
    // audioQueue — never blocks the tick.
    private func handleInterruptionNotification(_ note: Notification) {
        guard engineStartMode == .real else { return }
        guard let userInfo = note.userInfo,
              let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }
        switch type {
        case .began:
            handleInterruptionBegan()
        case .ended:
            let optionsValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
            handleInterruptionEnded(shouldResume: options.contains(.shouldResume))
        @unknown default:
            break
        }
    }
    #elseif os(macOS)
    private func handleAppResignActive() {
        guard engineStartMode == .real else { return }
        handleInterruptionBegan()
    }

    private func handleAppBecameActive() {
        guard engineStartMode == .real else { return }
        handleInterruptionEnded(shouldResume: true)
    }
    #endif

    #if os(iOS)
    // Called on the posting thread; only dispatches to audioQueue.
    private func handleRouteChangeNotification(_ note: Notification) {
        guard let value = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: value) else { return }
        handleRouteChange(reason: reason)
    }

    /// A device left or arrived, or the route was overridden: recover a stopped
    /// engine on the audio queue. Every other reason is ignored. Only
    /// dispatches; safe on any thread.
    func handleRouteChange(reason: AVAudioSession.RouteChangeReason) {
        guard engineStartMode == .real else { return }
        switch reason {
        case .oldDeviceUnavailable, .newDeviceAvailable, .override:
            audioQueue.async { [weak self] in self?.recoverStoppedEngine() }
        default:
            return
        }
    }
    #endif

    /// Engine configuration change → restart on the audio queue if the system
    /// stopped the engine. Only dispatches; safe on any thread.
    func handleEngineConfigurationChange() {
        guard engineStartMode == .real else { return }
        audioQueue.async { [weak self] in self?.recoverStoppedEngine() }
    }

    /// Interruption begin → pause engine on the audio queue. Hardware-free in
    /// skipped mode (no engine interaction).
    func handleInterruptionBegan() {
        guard engineStartMode == .real else { return }
        audioQueue.async { [weak self] in self?.pauseForInterruption() }
    }

    /// Interruption end → resume engine on the audio queue. No deadlock risk:
    /// handler only does `audioQueue.async`.
    func handleInterruptionEnded(shouldResume: Bool) {
        guard engineStartMode == .real else { return }
        guard shouldResume else { return }
        audioQueue.async { [weak self] in self?.resumeAfterInterruption() }
    }

    /// A stinger and the fire loop are closed, never resumed.
    private func pauseForInterruption() {
        isInterrupted = true
        closeStinger()
        closeFireLoop()
        if started { engine.pause() }
    }

    private func resumeAfterInterruption() {
        isInterrupted = false
        restartEngine()
    }

    /// Restarts an engine the system stopped. A running engine is left alone,
    /// so all notifications for one change, and any a restart posts itself,
    /// restart it at most once. Called ONLY on audioQueue.
    private func recoverStoppedEngine() {
        guard !engine.isRunning, !isInterrupted, graphConfigured else { return }
        activateAudioSession()
        restartEngine()
    }

    /// iOS: reactivates the session before a restart; no-op on macOS.
    private func activateAudioSession() {
        #if os(iOS)
        do {
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            Logger.audio.error("AVAudioSession activation failed: \(error.localizedDescription)")
        }
        #endif
    }

    /// Stops the engine, starts it and restarts every player: the one recovery
    /// path for an interruption's end, a configuration change and an iOS route
    /// change. Skipped while interrupted and before the graph is configured:
    /// at launch, didBecomeActive fires before any sound plays, and starting
    /// an unconfigured engine crashes. Stopping first also gives a clean start
    /// after pause/resume cycles (on macOS a paused engine still reports
    /// isRunning). A failed start logs once and leaves the engine stopped
    /// (started false, failed true). The restart that ends a failure replays
    /// the requests recorded meanwhile from silence. The fire loop is closed
    /// before the stop, so it is closed even when the start fails. Called ONLY
    /// on audioQueue.
    private func restartEngine() {
        guard !isInterrupted, graphConfigured else { return }
        closeFireLoop()
        engineRestartAttemptCount += 1
        engine.stop()
        do {
            try startOutputEngine()
            started = true
            let replaysRequests = failed
            failed = false
            if replaysRequests { discardMusicAndBedPlayback() }
            restartPlayersAfterEngineRestart()
            if replaysRequests {
                applyMusicCue(requestedMusicCue)
                applyAmbienceBed(requestedBedKey)
            }
        } catch {
            started = false
            failed = true
            engineRestartFailureCount += 1
            Logger.audio.error("AVAudioEngine restart failed: \(error.localizedDescription)")
        }
    }

    /// Drops every music track, the stinger and the bed stream and resets the
    /// recorded keys and the crossfade, so recorded requests can be applied
    /// again from silence. Called ONLY on audioQueue.
    private func discardMusicAndBedPlayback() {
        closeStinger()
        for key in Array(musicTracks.keys) { removeMusicTrack(key) }
        currentMusicKey = MusicCue.silenceKey
        crossfadeTargetKey = nil
        crossfadeStartGains = [:]
        crossfadeStep = 0
        bedStream?.stop()
        bedStream = nil
        currentBedKey = nil
    }

    /// A player node that lived through `engine.stop()` still reports
    /// `isPlaying` but renders nothing, so every node is stopped (the next
    /// sound on a voice then calls `play()` again) and the music and bed loops
    /// are started again at their current volumes. A stinger is closed, never
    /// resumed. Called ONLY on audioQueue.
    private func restartPlayersAfterEngineRestart() {
        closeStinger()
        musicIntensity = MusicIntensity()
        voicePool.forEach { $0.stop() }
        applyCrossfadeGains()
        musicTracks.values.forEach(startMusicTrack)
        applyBedVolume()
        startBedIfLoaded()
    }
}

// MARK: - Logging

private enum Logger {
    enum audio {
        static func error(_ message: String) {
            #if DEBUG
            print("[AudioEngine] \(message)")
            #endif
        }

        static func info(_ message: String) {
            #if DEBUG
            print("[AudioEngine] \(message)")
            #endif
        }
    }
}