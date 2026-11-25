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
/// compute `effectiveVolume` at play time, enqueue into the bounded pending
/// buffer, and dispatch `audioQueue.async`. Returns immediately (< 1 ms per
/// call even under burst).
///
/// All `AVAudioEngine` mutations happen exclusively on `audioQueue`, so the
/// engine is a single-owner thread (serial queue). `AudioRouter` state is
/// NSLock-protected and can be read from any thread.
///
/// `engineStartMode: .skipped` is used by hardware-free unit tests: in that
/// mode no AVAudioSession / AVAudioEngine start happens and drainPending
/// forwards captured `(SoundID, Float)` pairs to `router.sink` instead.
final class AudioEngine: AudioPlayback, @unchecked Sendable {

    // `AVAudioEngine`, mixer nodes, and player nodes are all confined to
    // `audioQueue`; `@unchecked Sendable` asserts that invariant manually.
    enum EngineStartMode: Sendable {
        case real
        case skipped
    }

    private struct PendingItem: Sendable {
        let soundID: AudioRouter.SoundID
        let volume: Float
    }

    static let pendingCap = 256

    let router: AudioRouter
    private let engineStartMode: EngineStartMode

    // Serial queue owning every AVAudioEngine mutation.
    private let audioQueue = DispatchQueue(label: "noirpx.audio.engine", qos: .userInitiated)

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
    private let musicMixer = AVAudioMixerNode()
    private var players: [AudioRouter.SoundID: AVAudioPlayerNode] = [:]
    private var buffers: [AudioRouter.SoundID: AVAudioPCMBuffer] = [:]
    private var graphConfigured = false
    private var started = false
    private var failed = false

    // Lifecycle observers removed in deinit.
    private var interruptionObservers: [Any] = []

    // 44.1 kHz mono float32 — matches AVAudioEngine output format; one
    // concrete format for every synthetic buffer (see PLAN.md spec §2.5).
    private let bufferFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 44_100,
        channels: 1,
        interleaved: false
    )!

    init(router: AudioRouter = AudioRouter(storage: UserDefaultsStorage()),
         engineStartMode: EngineStartMode = .real) {
        self.router = router
        self.engineStartMode = engineStartMode

        if engineStartMode == .real {
            setupAudioSession()
        }
        registerLifecycleObservers()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - AudioPlayback

    func play(_ event: AudioEvent) {
        let soundID = router.soundID(for: event)
        // Volume computed at play time, under the router lock: the value
        // enqueued with the event is the value in effect when it arrived.
        let volume = router.effectiveVolume(for: soundID)

        pendingLock.lock()
        pending.append(PendingItem(soundID: soundID, volume: volume))
        if pending.count > Self.pendingCap {
            pending.removeFirst(pending.count - Self.pendingCap) // drop-oldest
        }
        pendingLock.unlock()

        audioQueue.async { [weak self] in self?.drainPending() }
    }

    // MARK: - Test-accessible internals

    /// Number of items currently in the pending buffer (under lock).
    var pendingCount: Int {
        pendingLock.withLock { pending.count }
    }

    /// Snapshot of pending items (soundID, volume) under lock — used by tests.
    var pendingItems: [(soundID: AudioRouter.SoundID, volume: Float)] {
        pendingLock.withLock { pending.map { ($0.soundID, $0.volume) } }
    }

    /// Enables/disables drain pending execution. Tests disable drain to
    /// inspect the bounded queue before any async drain runs.
    func setDrainEnabled(_ enabled: Bool) {
        pendingLock.withLock { drainEnabled = enabled }
    }

    // MARK: - Private

    private func drainPending() {
        let items: [PendingItem]
        pendingLock.lock()
        items = pending
        if drainEnabled {
            pending.removeAll(keepingCapacity: true)
        }
        pendingLock.unlock()
        guard !items.isEmpty else { return }

        switch engineStartMode {
        case .skipped:
            // Hardware-free: forward captured pairs to the injectable sink.
            for item in items {
                router.sink?(item.soundID, item.volume)
            }
        case .real:
            guard !failed else { return }
            startIfNeeded()
            guard started else { return }
            configureGraphIfNeeded()
            for item in items {
                schedule(item.soundID, volume: item.volume)
            }
        }
    }

    private func schedule(_ soundID: AudioRouter.SoundID, volume: Float) {
        guard let buffer = buffers[soundID] else { return }
        let player: AVAudioPlayerNode
        if let existing = players[soundID] {
            player = existing
        } else {
            player = AVAudioPlayerNode()
            engine.attach(player)
            mixerFor(soundID).map { engine.connect(player, to: $0, format: bufferFormat) }
            players[soundID] = player
        }
        // Apply captured effective volume immediately before scheduling.
        // Per-player volume keeps each event's captured gain independent even
        // when players are reused across plays of the same SoundID.
        player.volume = volume
        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        if !player.isPlaying {
            player.play()
        }
    }

    private func mixerFor(_ soundID: AudioRouter.SoundID) -> AVAudioMixerNode? {
        switch soundID {
        case .ambientBed: return musicMixer
        default: return sfxMixer
        }
    }

    private func configureGraphIfNeeded() {
        guard !graphConfigured else { return }
        graphConfigured = true

        engine.attach(sfxMixer)
        engine.attach(musicMixer)
        engine.connect(sfxMixer, to: engine.mainMixerNode, format: bufferFormat)
        engine.connect(musicMixer, to: engine.mainMixerNode, format: bufferFormat)

        for soundID in AudioRouter.SoundID.allCases {
            guard let buffer = bufferFor(soundID) else { continue }
            buffers[soundID] = buffer
        }
    }

    private func startIfNeeded() {
        guard !started, !failed else { return }
        do {
            try engine.start()
            started = true
        } catch {
            started = false
            failed = true
            Logger.audio.error("AVAudioEngine start failed: \(error.localizedDescription)")
        }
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

    private func registerLifecycleObservers() {
        #if os(iOS)
        interruptionObservers.append(
            NotificationCenter.default.addObserver(
                forName: AVAudioSession.interruptionNotification,
                object: nil,
                queue: nil
            ) { [weak self] note in
                self?.handleInterruptionNotification(note)
            })
        #elseif os(macOS)
        interruptionObservers.append(
            NotificationCenter.default.addObserver(
                forName: NSApplication.didResignActiveNotification,
                object: nil,
                queue: nil
            ) { [weak self] _ in
                self?.handleAppResignActive()
            })
        interruptionObservers.append(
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

    /// Interruption begin → pause engine on the audio queue. Hardware-free in
    /// skipped mode (no engine interaction).
    func handleInterruptionBegan() {
        guard engineStartMode == .real else { return }
        audioQueue.async { [weak self] in self?.engine.pause() }
    }

    /// Interruption end → resume engine on the audio queue. No deadlock risk:
    /// handler only does `audioQueue.async`.
    func handleInterruptionEnded(shouldResume: Bool) {
        guard engineStartMode == .real else { return }
        guard shouldResume else { return }
        audioQueue.async { [weak self] in
            guard let self else { return }
            guard !self.failed else { return }
            do {
                try self.engine.start()
                self.started = true
            } catch {
                self.failed = true
            }
        }
    }

    // MARK: - Synthetic buffer table (deterministic, no RNG)

    private func bufferFor(_ soundID: AudioRouter.SoundID) -> AVAudioPCMBuffer? {
        switch soundID {
        case .explosionLow:   return makeToneBuffer(frequency: 110, duration: 0.050, amplitude: 0.30)
        case .explosionMedium: return makeToneBuffer(frequency: 90,  duration: 0.050, amplitude: 0.35)
        case .explosionHigh:   return makeToneBuffer(frequency: 70,  duration: 0.050, amplitude: 0.40)
        case .spellCast:      return makeToneBuffer(frequency: 660, duration: 0.030, amplitude: 0.20)
        case .creatureHurt:   return makeToneBuffer(frequency: 330, duration: 0.040, amplitude: 0.25)
        case .creatureDeath:  return makeToneBuffer(frequency: 220, duration: 0.050, amplitude: 0.30)
        case .materialContact:return makeToneBuffer(frequency: 880, duration: 0.020, amplitude: 0.15)
        case .ambientBed:     return makeToneBuffer(frequency: 55,  duration: 0.050, amplitude: 0.10)
        }
    }

    /// A decaying sine burst — deterministic, no RNG, allocated once per ID.
    private func makeToneBuffer(frequency: Double, duration: Double, amplitude: Float) -> AVAudioPCMBuffer? {
        let frameCount = AVAudioFrameCount(bufferFormat.sampleRate * duration)
        guard frameCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: bufferFormat, frameCapacity: frameCount) else { return nil }
        buffer.frameLength = frameCount
        guard let channel = buffer.floatChannelData?[0] else { return nil }
        let sampleRate = bufferFormat.sampleRate
        let decay = duration * 0.25
        for i in 0..<Int(frameCount) {
            let t = Double(i) / sampleRate
            let envelope = exp(-t / max(decay, 0.001))
            channel[i] = amplitude * Float(sin(2.0 * .pi * frequency * t) * envelope)
        }
        return buffer
    }
}

// MARK: - SoundID case enumeration for buffer table coverage

extension AudioRouter.SoundID: CaseIterable {
    public static var allCases: [AudioRouter.SoundID] {
        [.explosionLow, .explosionMedium, .explosionHigh, .spellCast, .creatureHurt, .creatureDeath, .materialContact, .ambientBed]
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
    }
}
