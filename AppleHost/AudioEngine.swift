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
/// compute `effectiveVolume` at play time, resolve the asset buffer, enqueue
/// into the bounded pending buffer, and dispatch `audioQueue.async`. Returns
/// immediately (< 1 ms per call even under burst).
///
/// All `AVAudioEngine` mutations happen exclusively on `audioQueue`, so the
/// engine is a single-owner thread (serial queue). `AudioRouter` state is
/// NSLock-protected and can be read from any thread.
///
/// `engineStartMode: .skipped` is used by hardware-free unit tests: in that
/// mode no AVAudioSession / AVAudioEngine start happens and drainPending
/// forwards captured `(SoundID, Float, Float)` pairs to `router.sink` instead.

/// Extracts the spatial position from an `AudioEvent`, or `nil` for positionless events.
extension AudioEvent {
    var position: CellPosition? {
        switch self {
        case .explosion(let center, _, _): return center
        case .spellCast(let origin, _, _): return origin
        case .creatureHurt(_, let position, _, _): return position
        case .creatureDeath(_, let position, _): return position
        case .materialContact(_, let position, _, _): return position
        case .ambientBed: return nil
        }
    }
}

final class AudioEngine: AudioPlayback, @unchecked Sendable {

    // `AVAudioEngine`, mixer nodes, and player nodes are all confined to
    // `audioQueue`; `@unchecked Sendable` asserts that invariant manually.
    enum EngineStartMode: Sendable {
        case real
        case skipped
    }

    private struct PendingItem: @unchecked Sendable {
        let soundID: AudioRouter.SoundID
        let volume: Float
        let pan: Float
        let buffer: AVAudioPCMBuffer?
    }

    static let pendingCap = 256

    let router: AudioRouter
    private let engineStartMode: EngineStartMode
    private let assetLoader: AudioAssetLoader
    // Manifest: SoundID key → asset filename (without extension), loaded from
    // AudioManifest.json in the bundle. Fallback naming convention used if
    // the manifest is missing or lacks an entry.
    private var manifest: [String: String] = [:]
    // Manifest defaults: key → fallback asset name (e.g. "ambientBed" → "ambient-surface").
    private var manifestDefaults: [String: String] = [:]
    // Spell-specific buffers keyed by spellId (loaded on demand). Protected by
    // cacheLock since play() may call buffer(for:) from any thread.
    private var spellBuffers: [String: AVAudioPCMBuffer] = [:]
    // Biome-specific ambient buffers keyed by biome name (loaded on demand).
    private var ambientBuffers: [String: AVAudioPCMBuffer] = [:]
    // Protects spellBuffers and ambientBuffers against concurrent play() calls.
    private let cacheLock = NSLock()

    // Serial queue owning every AVAudioEngine mutation.
    private let audioQueue = DispatchQueue(label: "noirpx.audio.engine", qos: .userInitiated)

    // Listener position (character body center). Updated from GameModel on the
    // main thread; read from play() on the tick thread. Protected by listenerLock.
    private let listenerLock = NSLock()
    private var _listenerPosition: CellPosition?

    /// Current listener position (character center). Thread-safe accessor.
    var listenerPosition: CellPosition? {
        get { listenerLock.withLock { _listenerPosition } }
        set { listenerLock.withLock { _listenerPosition = newValue } }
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
    private let musicMixer = AVAudioMixerNode()
    private var players: [AudioRouter.SoundID: AVAudioPlayerNode] = [:]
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
         engineStartMode: EngineStartMode = .real,
         assetLoader: AudioAssetLoader = AudioAssetLoader()) {
        self.router = router
        self.engineStartMode = engineStartMode
        self.assetLoader = assetLoader
        self.manifest = Self.loadManifest(from: assetLoader.bundle)
        self.manifestDefaults = Self.loadDefaults(from: assetLoader.bundle)

        if engineStartMode == .real {
            setupAudioSession()
        }
        registerLifecycleObservers()

        // Pre-warm the asset cache on audioQueue so the first play() never
        // blocks the fixed simulation tick on a synchronous file read/decode.
        if engineStartMode == .real {
            audioQueue.async { [weak self] in self?.preloadAssets() }
        }
    }

    private static func loadManifest(from bundle: Bundle) -> [String: String] {
        var result: [String: String] = [:]
        guard let url = bundle.url(forResource: "AudioManifest", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let assets = json["assets"] as? [String: String] else {
            return result
        }
        for (key, filename) in assets {
            result[key] = filename.replacingOccurrences(of: ".caf", with: "")
        }
        return result
    }

    private static func loadDefaults(from bundle: Bundle) -> [String: String] {
        var result: [String: String] = [:]
        guard let url = bundle.url(forResource: "AudioManifest", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let defaults = json["defaults"] as? [String: String] else {
            return result
        }
        for (key, filename) in defaults {
            result[key] = filename.replacingOccurrences(of: ".caf", with: "")
        }
        return result
    }

    /// Pre-loads every manifest asset onto the audio queue so play() hits
    // a cached buffer on the tick thread.
    private func preloadAssets() {
        for soundID in AudioRouter.SoundID.allCases {
            let assetName: String
            switch soundID {
            case .explosionLow:   assetName = manifest["explosionLow"]   ?? "explosion-low"
            case .explosionMedium: assetName = manifest["explosionMedium"] ?? "explosion-medium"
            case .explosionHigh:   assetName = manifest["explosionHigh"]   ?? "explosion-high"
            case .spellCast:      assetName = manifest["spellCast"]      ?? "spell"
            case .creatureHurt:   assetName = manifest["creatureHurt"]   ?? "creature-hurt"
            case .creatureDeath:  assetName = manifest["creatureDeath"]  ?? "creature-death"
            case .materialContact:assetName = manifest["materialContact"] ?? "material-contact"
            case .ambientBed:     assetName = manifestDefaults["ambientBed"] ?? manifest["ambientBed"] ?? "ambient-surface"
            }
            let _ = assetLoader.load(named: assetName)
        }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - AudioPlayback

    func play(_ event: AudioEvent) {
        let soundID = router.soundID(for: event)
        // Volume computed at play time, under the router lock: the value
        // enqueued with the event is the value in effect when it arrived.
        let baseVolume = router.effectiveVolume(for: soundID)
        // Resolve buffer for this event (spell/ambient specifics handled here).
        let buffer = buffer(for: event, soundID: soundID)

        // Missing asset → silent no-op with logged warning.
        // In .skipped mode, buffers aren't needed for sink path; only warn if asset missing.
        if buffer == nil {
            logMissingAsset(event: event, soundID: soundID)
            if engineStartMode == .real {
                return
            }
            // .skipped: enqueue anyway (nil buffer) so sink fires with soundID/volume.
        }

        // Compute spatial parameters (pan, gain) under listenerLock.
        // ambientBed is positionless → pan 0, gain 1.
        var pan: Float = 0
        var gain: Float = 1
        if soundID != .ambientBed, let eventPos = event.position {
            let listenerPos = _listenerPosition ?? eventPos // no listener → at-listener
            let mix = SpatialAudio.mix(eventPos: eventPos, listenerPos: listenerPos)
            pan = mix.pan
            gain = mix.gain
        }

        let effectiveVolume = baseVolume * gain

        pendingLock.lock()
        pending.append(PendingItem(soundID: soundID, volume: effectiveVolume, pan: pan, buffer: buffer))
        if pending.count > Self.pendingCap {
            pending.removeFirst(pending.count - Self.pendingCap) // drop-oldest
        }
        pendingLock.unlock()

        audioQueue.async { [weak self] in self?.drainPending() }
    }

    /// Resolve the buffer for an event, handling spell/biome specifics.
    private func buffer(for event: AudioEvent, soundID: AudioRouter.SoundID) -> AVAudioPCMBuffer? {
        switch event {
        case .spellCast(_, let spellId, _):
            // Try spell-specific buffer first, fall back to default spell buffer.
            cacheLock.lock()
            if let cached = spellBuffers[spellId] {
                cacheLock.unlock()
                return cached
            }
            cacheLock.unlock()
            let assetName = manifest["spell\(spellId.prefix(1).uppercased())\(spellId.dropFirst())"]
                ?? manifest["spellCast"]
                ?? "spell"
            let buffer = assetLoader.load(named: assetName)
            cacheLock.lock()
            if buffer != nil { spellBuffers[spellId] = buffer }
            cacheLock.unlock()
            return buffer

        case .ambientBed(let biome, _):
            // Try biome-specific buffer, fall back to default ambient.
            cacheLock.lock()
            if let cached = ambientBuffers[biome] {
                cacheLock.unlock()
                return cached
            }
            cacheLock.unlock()
            let assetName = manifestDefaults["ambient\(biome.prefix(1).uppercased())\(biome.dropFirst())"]
                ?? manifest["ambient\(biome.prefix(1).uppercased())\(biome.dropFirst())"]
                ?? manifestDefaults["ambientBed"]
                ?? manifest["ambientBed"]
                ?? "ambient-surface"
            let buffer = assetLoader.load(named: assetName)
            cacheLock.lock()
            if buffer != nil { ambientBuffers[biome] = buffer }
            cacheLock.unlock()
            return buffer

        default:
            // Load via asset loader (works in both .real and .skipped modes).
            let assetName: String
            switch soundID {
            case .explosionLow:   assetName = manifest["explosionLow"]   ?? "explosion-low"
            case .explosionMedium: assetName = manifest["explosionMedium"] ?? "explosion-medium"
            case .explosionHigh:   assetName = manifest["explosionHigh"]   ?? "explosion-high"
            case .spellCast:      assetName = manifest["spellCast"]      ?? "spell"
            case .creatureHurt:   assetName = manifest["creatureHurt"]   ?? "creature-hurt"
            case .creatureDeath:  assetName = manifest["creatureDeath"]  ?? "creature-death"
            case .materialContact:assetName = manifest["materialContact"] ?? "material-contact"
            case .ambientBed:     assetName = manifest["ambientBed"]     ?? "ambient-surface"
            }
            return assetLoader.load(named: assetName)
        }
    }

    private func logMissingAsset(event: AudioEvent, soundID: AudioRouter.SoundID) {
        print("[AudioEngine] Missing asset for event \(event), soundID \(soundID) — silent no-op")
    }

    // MARK: - Test-accessible internals

    /// Number of items currently in the pending buffer (under lock).
    var pendingCount: Int {
        pendingLock.withLock { pending.count }
    }

    /// Snapshot of pending items (soundID, volume, pan) under lock — used by tests.
    var pendingItems: [(soundID: AudioRouter.SoundID, volume: Float, pan: Float)] {
        pendingLock.withLock { pending.map { ($0.soundID, $0.volume, $0.pan) } }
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
            // Hardware-free: forward captured triples (soundID, volume, pan) to the injectable sink.
            for item in items {
                router.sink?(item.soundID, item.volume, item.pan)
            }
        case .real:
            guard !failed else { return }
            configureGraphIfNeeded()
            startIfNeeded()
            guard started else { return }
            for item in items {
                schedule(item.soundID, volume: item.volume, pan: item.pan, buffer: item.buffer)
            }
        }
    }

    private func schedule(_ soundID: AudioRouter.SoundID, volume: Float, pan: Float, buffer: AVAudioPCMBuffer?) {
        guard let buffer else { return }
        let player: AVAudioPlayerNode
        if let existing = players[soundID] {
            player = existing
        } else {
            player = AVAudioPlayerNode()
            engine.attach(player)
            mixerFor(soundID).map { engine.connect(player, to: $0, format: bufferFormat) }
            players[soundID] = player
        }
        // Apply captured effective volume and pan immediately before scheduling.
        // Per-player volume/pan keeps each event's captured gain/pan independent even
        // when players are reused across plays of the same SoundID.
        player.volume = volume
        player.pan = pan
        let options: AVAudioPlayerNodeBufferOptions = soundID == .ambientBed ? [.loops] : []
        player.scheduleBuffer(buffer, at: nil, options: options, completionHandler: nil)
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
            // Only resume if engine was previously started. At launch, didBecomeActive
            // fires before any sound plays, so started==false and graph is unconfigured.
            // Attempting to start an unconfigured engine crashes.
            guard self.started else { return }
            // On macOS, isRunning is true even when paused. Stop first to ensure
            // a clean restart — AVAudioEngine.start() can crash if graph is in
            // an invalid state after pause/resume cycles.
            self.engine.stop()
            do {
                try self.engine.start()
                self.started = true
            } catch {
                self.failed = true
                Logger.audio.error("AVAudioEngine restart failed: \(error.localizedDescription)")
            }
        }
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
