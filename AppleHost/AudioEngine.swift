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
/// mode the mixer graph is configured and the AVAudioEngine is started (errors
/// are captured into `failed`), but no AVAudioSession is activated. drainPending
/// forwards captured `(SoundID, Float, Float)` pairs to `router.sink` and also
/// emits `MixerTrace` records via `mixerSink` for each drained event.

/// Extracts the spatial position from an `AudioEvent`, or `nil` for positionless events.
extension AudioEvent {
    var position: CellPosition? {
        switch self {
        case .explosion(let center, _, _, _): return center
        case .spellCast(let origin, _, _, _): return origin
        case .creatureHurt(_, let position, _, _, _): return position
        case .creatureDeath(_, let position, _, _): return position
        case .materialContact(_, _, let position, _, _): return position
        case .ambientBed: return nil
        case .ambientStop: return nil
        }
    }
    var tick: UInt64 {
        switch self {
        case .explosion(_, _, _, let tick): return tick
        case .spellCast(_, _, _, let tick): return tick
        case .creatureHurt(_, _, _, _, let tick): return tick
        case .creatureDeath(_, _, _, let tick): return tick
        case .materialContact(_, _, _, _, let tick): return tick
        case .ambientBed(_, let tick): return tick
        case .ambientStop(let tick): return tick
        }
    }
}

final class AudioEngine: AudioPlayback, @unchecked Sendable {

    enum EngineStartMode: Sendable {
        case real
        case skipped
        /// No audio output at all: the graph is never configured, the engine
        /// never starts, and drained events are dropped (headless mode).
        case disabled
    }

    private struct PendingItem: @unchecked Sendable {
        let soundID: AudioRouter.SoundID
        let volume: Float
        let pan: Float
        let buffer: AVAudioPCMBuffer?
        let position: CellPosition?
        let tick: UInt64
        // Only for .ambientBed: biome string for dual-layer scheduling.
        let biome: String?
        let resolvedAssetName: String?
    }

    /// Trace record emitted by .skipped mode for each drained event.
    /// Separate from the existing `(SoundID, Float, Float)` `sink` path.
    public struct MixerTrace: Equatable, Sendable {
        public let soundID: AudioRouter.SoundID
        public let bus: AudioRouter.Bus
        public let priority: UInt8
        public let voiceIndex: Int?
        public let tick: UInt64
        public let duckGain: Float
        public let effectiveVolume: Float

        public init(soundID: AudioRouter.SoundID, bus: AudioRouter.Bus, priority: UInt8,
                    voiceIndex: Int?, tick: UInt64, duckGain: Float, effectiveVolume: Float) {
            self.soundID = soundID
            self.bus = bus
            self.priority = priority
            self.voiceIndex = voiceIndex
            self.tick = tick
            self.duckGain = duckGain
            self.effectiveVolume = effectiveVolume
        }
    }

    static let pendingCap = 256

    let router: AudioRouter
    private let engineStartMode: EngineStartMode
    let assetLoader: AudioAssetLoader
    // Manifest: SoundID key → asset filename (without extension), loaded from
    // AudioManifest.json in the bundle. Fallback naming convention used if
    // the manifest is missing or lacks an entry.
    var manifest: [String: String] = [:]
    // Manifest defaults: key → fallback asset name (e.g. "ambientBed" → "ambient-surface").
    private var manifestDefaults: [String: String] = [:]
    // Spell-specific buffers keyed by spellId (loaded on demand). Protected by
    // cacheLock since play() may call buffer(for:) from any thread.
    private var spellBuffers: [String: AVAudioPCMBuffer] = [:]
    // Music buffers keyed by biome slug, then layer (0 = base, 1 = layer1).
    // Protected by cacheLock since play() loads buffers from the tick thread.
    private var musicBuffers: [String: [Int: AVAudioPCMBuffer]] = [:]
    // Protects spellBuffers, musicBuffers against concurrent play() calls.
    private let cacheLock = NSLock()

    // Serial queue owning every AVAudioEngine mutation.
    let audioQueue = DispatchQueue(label: "noirpx.audio.engine", qos: .userInitiated)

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
    private let ambientMixer = AVAudioMixerNode()
    private let musicMixer = AVAudioMixerNode()
    private let voiceMixer = AVAudioMixerNode()
    private let masterMixer = AVAudioMixerNode()
    // Fixed indexed pool of 128 AVAudioPlayerNode, replacing the per-SoundID
    // `players` dictionary. VoiceAllocator owns index assignment; this pool
    // holds the nodes.
    private var voicePool: [AVAudioPlayerNode] = []
    // Maps voiceIndex → bus it is currently connected to, for reconnection on steal.
    private var voiceBusMap: [Int: AudioRouter.Bus] = [:]
    // Pure voice allocator with priority stealing (Foundation-only).
    private var voiceAllocator = VoiceAllocator()
    private var graphConfigured = false
    private var started = false
    private var failed = false

    // MARK: - Internal test accessors

    /// The underlying AVAudioEngine instance (for test introspection).
    internal var avEngine: AVAudioEngine { engine }

    /// Bus mixer nodes (for test introspection of graph connectivity).
    internal var sfxMixerNode: AVAudioMixerNode { sfxMixer }
    internal var ambientMixerNode: AVAudioMixerNode { ambientMixer }
    internal var musicMixerNode: AVAudioMixerNode { musicMixer }
    internal var voiceMixerNode: AVAudioMixerNode { voiceMixer }
    internal var masterMixerNode: AVAudioMixerNode { masterMixer }

    /// Force graph configuration (normally lazy on first drain in .real mode).
    internal func configureGraphIfNeededForTesting() {
        audioQueue.sync { configureGraphIfNeeded() }
    }

    /// True once the audio output engine has been started.
    internal var isEngineRunningForTesting: Bool {
        audioQueue.sync { engine.isRunning }
    }

    /// Synchronously drain the pending buffer on the audio queue (for tests).
    internal func drainPendingForTesting() {
        audioQueue.sync { drainPending() }
    }

    /// Expose manifest for test verification (e.g., counting music keys).
    internal func manifestForTesting() -> [String: String] {
        manifest
    }

    /// Load an asset buffer for test verification (non-empty, 44.1 kHz mono).
    internal func loadAssetForTesting(named assetName: String) -> AVAudioPCMBuffer? {
        assetLoader.load(named: assetName)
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

    // Music player nodes keyed by biome slug + layer (0 = base, 1 = layer1).
    // Accessed ONLY on audioQueue (in handleAmbientBiomeChange and related).
    private var ambientPlayers: [String: [Int: AVAudioPlayerNode]] = [:]
    // Current biome slug for ambientBed (to detect changes).
    // Accessed ONLY on audioQueue.
    private var currentAmbientBiome: String? = nil

    // Crossfade state (accessed ONLY on audioQueue).
    private var crossfadeTargetBiome: String? = nil
    private var crossfadeStep: Int = 0
    private var crossfadeOutgoingGain: Float = 1.0
    private var crossfadeIncomingGain: Float = 0.0
    private var lastKnownMusicVolume: Float = 1.0
    private var crossfadeTickPending: Bool = false
    private let crossfadeTotalSteps: Int = 120
    private let crossfadeTickInterval: TimeInterval = 1.0 / 60.0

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

    // Retrigger cooldown: last play tick per (assetName|bucketX|bucketY).
    // Key format: "assetName|bx|by". Accessed ONLY on audioQueue.
    private var lastPlayTickByAssetBucket: [String: UInt64] = [:]

    // Material asset name lookup table (single source of truth for host-side keys).
    // Built once at init from Material.allCases via assetName.
    private let materialAssetNames: [Material: String] = Dictionary(
        uniqueKeysWithValues: Material.allCases.map { ($0, $0.assetName) }
    )

    // Precomputed pair-key table indexed by [Material.rawValue][Material.rawValue]
    // → canonical "impact-A-B" key (alphabetical by assetName).
    // Zero allocation on hot path: table lookup only.
    // Uses lazy to avoid referencing materialAssetNames during stored-property init.
    private lazy var pairKeyTable: [[String]] = {
        let count = Material.allCases.count
        var table = Array(repeating: Array(repeating: "", count: count), count: count)
        for a in Material.allCases {
            for b in Material.allCases {
                let nameA = materialAssetNames[a]!
                let nameB = materialAssetNames[b]!
                table[Int(a.rawValue)][Int(b.rawValue)] = nameA <= nameB ? "impact-\(nameA)-\(nameB)" : "impact-\(nameB)-\(nameA)"
            }
        }
        return table
    }()

    private func pairKey(_ a: Material, _ b: Material) -> String {
        pairKeyTable[Int(a.rawValue)][Int(b.rawValue)]
    }

    // Preload table: (Material, Material) canonical pair → resolved asset name that loads.
    // Built once in preloadAssets() on audioQueue. Key is (minRaw << 8 | maxRaw) for order independence.
    var contactBufferTable: [UInt16: String] = [:]

    /// Pair resolution function (internal, pure, order-independent except primary fallback).
    private func resolveMaterialContactAssetPair(
        material: Material,
        secondaryMaterial: Material,
        manifest: [String: String]
    ) -> String {
        // Step 1: Pair key (canonical, alphabetical by assetName)
        let key = pairKey(material, secondaryMaterial)  // e.g. "impact-rock-water"
        if let asset = manifest[key] { return asset }

        // Step 2: Water special case — any pair containing water → water-splash
        if material == .water || secondaryMaterial == .water {
            return manifest["impact-water"] ?? "water-splash"
        }

        // Step 3: Fire special case — any pair containing fire (and not water) → fire-crackle
        if material == .fire || secondaryMaterial == .fire {
            return manifest["impact-fire"] ?? "fire-crackle"
        }

        // Step 4: Primary material fallback (order matters here: first argument wins)
        let primaryKey = "impact-\(material.assetName)"
        if let asset = manifest[primaryKey] { return asset }

        // Step 5: Manifest materialContact entry
        if let asset = manifest["materialContact"] { return asset }

        // Step 6: Hardcoded ultimate fallback
        return "material-contact"
    }

    /// Resolves the asset name for a material contact event using the fallback chain.
    /// Exposed as `internal` for testing with custom manifests.
    internal func resolveMaterialContactAsset(
        material: Material,
        secondaryMaterial: Material?,
        manifest: [String: String]
    ) -> String {
        // Goal algorithm: materialB = secondaryMaterial ?? material, then pair key
        let materialB = secondaryMaterial ?? material

        // Step 1: Pair key (always, including self-contact)
        let key = pairKey(material, materialB)
        if let asset = manifest[key],
           assetLoader.load(named: asset) != nil { return asset }

        // Step 2: Water fallback — if either material is water
        if material == .water || materialB == .water {
            if assetLoader.load(named: "water-splash") != nil { return "water-splash" }
        }

        // Step 3: Fire fallback — if either material is fire (and not water, handled above)
        if material == .fire || materialB == .fire {
            if assetLoader.load(named: "fire-crackle") != nil { return "fire-crackle" }
        }

        // Step 4: Primary material fallback (first arg is primary)
        let primaryKey = "impact-\(materialAssetNames[material]!)"
        if let asset = manifest[primaryKey],
           assetLoader.load(named: asset) != nil { return asset }

        // Step 5: Manifest materialContact entry
        if let asset = manifest["materialContact"],
           assetLoader.load(named: asset) != nil { return asset }

        // Step 6: Hardcoded ultimate fallback
        return "material-contact"
    }

    init(router: AudioRouter = AudioRouter(storage: UserDefaultsStorage()),
         engineStartMode: EngineStartMode = .real,
         assetLoader: AudioAssetLoader = AudioAssetLoader()) {
        self.router = router
        self.engineStartMode = engineStartMode
        self.assetLoader = assetLoader
        self.manifest = Self.loadManifest(from: assetLoader.bundle)
        
        self.manifestDefaults = Self.loadDefaults(from: assetLoader.bundle)
        
        // Build contact buffer table synchronously so it's ready before any play()
        // calls from other threads. PreloadAssets() still runs async for other assets.
        buildContactBufferTable()

        if engineStartMode == .real {
            setupAudioSession()
        }
        registerLifecycleObservers()

        // Pre-warm the asset cache on audioQueue so the first play() never
        // blocks the fixed simulation tick on a synchronous file read/decode.
        // In .skipped mode this enables crossfade tests that inspect musicLayerState.
        audioQueue.async { [weak self] in self?.preloadAssets() }
    }

    private static func loadManifest(from bundle: Bundle) -> [String: String] {
        var result: [String: String] = [:]
        guard let url = bundle.url(forResource: "AudioManifest", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let version = json["version"] as? Int,
              version == 2,
              let assets = json["assets"] as? [String: String] else {
            // Missing/invalid version or assets: return empty manifest (graceful fallback).
            return result
        }
        for (key, filename) in assets {
            result[key] = filename.replacingOccurrences(of: ".caf", with: "")
        }
        return result
    }

    /// No-arg manifest loader for tests; reads `AudioManifest.json` from the
    /// main bundle. Exposed `internal` so tests can @testable-import it.
    internal static func loadManifest() -> [String: String] {
        Self.loadManifest(from: Bundle.main)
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

    /// Convert a biome display name (e.g., "Mossy Surface") to manifest slug (e.g., "surface").
    private func biomeSlug(for biome: String) -> String {
        switch biome.lowercased() {
        case "mossy surface", "surface": return "surface"
        case "collapsed mine", "mine": return "mine"
        case "coal works", "coal": return "coal"
        case "flooded galleries", "flooded": return "flooded"
        case "frozen vault", "frozen": return "frozen"
        case "fungal hollow", "fungal": return "fungal"
        case "ember shafts", "ember": return "ember"
        case "crystal lab", "crystallab": return "crystallab"
        default:
            // Fallback: kebab-case lowercase (spaces → hyphens, remove non-alphanum)
            let slug = biome.lowercased()
                .replacingOccurrences(of: " ", with: "-")
                .replacingOccurrences(of: "'", with: "")
                .filter { $0.isLetter || $0.isNumber || $0 == "-" }
            return slug
        }
    }

    /// Resolve music asset names for a biome slug, using manifest fallback chain.
    /// Returns (baseAssetName, layer1AssetName).
    private func musicAssetNames(for biomeSlug: String) -> (String, String) {
        let baseKey = "music-\(biomeSlug)-base"
        let layer1Key = "music-\(biomeSlug)-layer1"

        let baseName = manifest[baseKey]
            ?? manifestDefaults["musicBase"]
            ?? manifest["musicBase"]
            ?? "music-surface-base"

        let layer1Name = manifest[layer1Key]
            ?? manifestDefaults["musicLayer1"]
            ?? manifest["musicLayer1"]
            ?? "music-surface-layer1"

        return (baseName, layer1Name)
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
            case .ambientBed:     assetName = manifestDefaults["ambient"] ?? manifest["ambientBed"] ?? "ambient-surface"
            case .ambientStop:    continue // control event: no asset to preload
            }
            let _ = assetLoader.load(named: assetName)
        }
        // Preload all music assets (base and layer1 for all biomes) so the first
        // ambientBed play() never decodes on the tick thread.
        for (key, filename) in manifest where key.hasPrefix("music-") && (key.hasSuffix("-base") || key.hasSuffix("-layer1")) {
            let _ = assetLoader.load(named: filename)
        }
        buildContactBufferTable()
    }

    /// Build the contact buffer table for all material pairs.
    /// Called once on audioQueue during preloadAssets().
    private func buildContactBufferTable() {
        var missingLogged: Set<String> = []

        for a in Material.allCases {
            for b in Material.allCases {
                // Canonical key: (minRaw << 8 | maxRaw) for order independence
                let minRaw = min(a.rawValue, b.rawValue)
                let maxRaw = max(a.rawValue, b.rawValue)
                let assetName = resolveMaterialContactAssetPair(
                    material: a,
                    secondaryMaterial: b,
                    manifest: manifest
                )
                let buffer = assetLoader.load(named: assetName)
                if buffer == nil, !missingLogged.contains(assetName) {
                    print("[AudioEngine] Missing contact asset '\(assetName)' at preload; will be silent at runtime")
                    missingLogged.insert(assetName)
                }
                contactBufferTable[UInt16(minRaw) << 8 | UInt16(maxRaw)] = assetName
            }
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
        // ambientStop is a control event: it has no asset and must always be enqueued.
        if buffer == nil {
            if soundID == .ambientStop {
                // Control event: enqueue without logging a missing asset.
            } else {
                logMissingAsset(event: event, soundID: soundID)
                if engineStartMode == .real {
                    return
                }
                // .skipped: enqueue anyway (nil buffer) so sink fires with soundID/volume.
            }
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

        let intensityScale: Float = {
            if case .materialContact(_, _, _, let intensity, _) = event {
                return Float(intensity) / 255.0
            }
            return 1.0
        }()
        let effectiveVolume = baseVolume * gain * intensityScale

        // Extract biome for ambientBed to enable dual-layer scheduling.
        // Resolve asset name for cooldown key (only used for materialContact).
        let biome: String?
        let resolvedAssetName: String?
        if case .ambientBed(let b, _) = event {
            biome = b
            resolvedAssetName = nil
        } else if case .materialContact(let mat, let sec?, _, _, _) = event {
            biome = nil
            resolvedAssetName = resolveMaterialContactAssetPair(material: mat, secondaryMaterial: sec, manifest: manifest)
        } else if case .materialContact(let mat, nil, _, _, _) = event {
            biome = nil
            resolvedAssetName = resolveMaterialContactAssetPair(material: mat, secondaryMaterial: mat, manifest: manifest)
        } else {
            biome = nil
            resolvedAssetName = nil
        }

        pendingLock.lock()
        let wasEmpty = pending.isEmpty
        pending.append(PendingItem(soundID: soundID, volume: effectiveVolume, pan: pan, buffer: buffer, position: event.position, tick: event.tick, biome: biome, resolvedAssetName: resolvedAssetName))
        if pending.count > Self.pendingCap {
            // Priority-based overflow: drop oldest item with LOWEST priority
            let minPriority = pending.map { $0.soundID.priority }.min()!
            if let oldestLowIndex = pending.firstIndex(where: { $0.soundID.priority == minPriority }) {
                pending.remove(at: oldestLowIndex)
            }
        }
        let needsDrain = wasEmpty && !pending.isEmpty
        pendingLock.unlock()

        if needsDrain {
            audioQueue.async { [weak self] in self?.drainPending() }
        }
    }

    /// Resolve the buffer for an event, handling spell/biome specifics.
    internal func buffer(for event: AudioEvent, soundID: AudioRouter.SoundID) -> AVAudioPCMBuffer? {
        switch event {
        case .spellCast(_, let spellId, _, _):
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
            // Load both music layers (base + layer1) for the biome slug into musicBuffers.
            let slug = biomeSlug(for: biome)
            let (baseName, layer1Name) = musicAssetNames(for: slug)

            cacheLock.lock()
            // Check if both layers already cached.
            if let layers = musicBuffers[slug],
               layers[0] != nil,
               layers[1] != nil {
                cacheLock.unlock()
                return layers[0] // return base buffer for pending item (sink path)
            }
            cacheLock.unlock()

            // Load both buffers.
            let baseBuffer = assetLoader.load(named: baseName)
            let layer1Buffer = assetLoader.load(named: layer1Name)

            cacheLock.lock()
            if musicBuffers[slug] == nil {
                musicBuffers[slug] = [:]
            }
            if let b = baseBuffer { musicBuffers[slug]![0] = b }
            if let l = layer1Buffer { musicBuffers[slug]![1] = l }
            cacheLock.unlock()

            return baseBuffer // return base buffer for pending item (sink path)

        case .ambientStop:
            // Control event: no audio asset to load.
            return nil

        case .materialContact(let material, let secondaryMaterial, _, _, _):
            // Use preload table (O(1) lookup, no manifest access, no logging)
            let materialB = secondaryMaterial ?? material
            let minRaw = min(material.rawValue, materialB.rawValue)
            let maxRaw = max(material.rawValue, materialB.rawValue)
            let tableKey = UInt16(minRaw) << 8 | UInt16(maxRaw)
            if let assetName = contactBufferTable[tableKey] {
                return assetLoader.load(named: assetName)
            }
            // Fallback if table not built yet (race in tests) - resolve on demand
            let resolvedAsset = resolveMaterialContactAsset(
                material: material,
                secondaryMaterial: secondaryMaterial,
                manifest: manifest
            )
            return assetLoader.load(named: resolvedAsset)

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
            case .materialContact: assetName = manifest["materialContact"] ?? "material-contact"
            case .ambientBed:     assetName = manifest["ambientBed"]     ?? "ambient-surface"
            case .ambientStop:    fatalError("unreachable - handled above")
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

    /// Synchronous snapshot of music player state for a biome (for tests).
    /// Must be called on audioQueue or via audioQueue.sync.
    func musicLayerState(forBiome biome: String) -> [(layer: Int, volume: Float, isPlaying: Bool)]? {
        var result: [(Int, Float, Bool)]? = nil
        audioQueue.sync {
            if let base = ambientPlayers[biome]?[0] {
                result = [(0, base.volume, base.isPlaying)]
                if let layer1 = ambientPlayers[biome]?[1] {
                    result!.append((1, layer1.volume, layer1.isPlaying))
                }
            }
        }
        return result
    }

    /// Synchronous snapshot of crossfade state (for tests).
    /// Returns (targetBiome, step, outgoingGain, incomingGain).
    func crossfadeState() -> (targetBiome: String?, step: Int, outgoingGain: Float, incomingGain: Float) {
        var result: (String?, Int, Float, Float) = (nil, 0, 1.0, 0.0)
        audioQueue.sync {
            result = (crossfadeTargetBiome, crossfadeStep, crossfadeOutgoingGain, crossfadeIncomingGain)
        }
        return result
    }

    /// Synchronously advance crossfade by one step (for .skipped mode tests).
    /// Must be called on audioQueue or via audioQueue.sync.
    func advanceCrossfadeForTesting() {
        audioQueue.sync {
            guard crossfadeStep < crossfadeTotalSteps else { return }
            crossfadeStep += 1
            let p = Float(crossfadeStep) / Float(crossfadeTotalSteps)
            crossfadeOutgoingGain = cos(p * .pi / 2)
            crossfadeIncomingGain = sin(p * .pi / 2)
            applyCrossfadeGains()
            if crossfadeStep >= crossfadeTotalSteps {
                completeCrossfade()
            }
        }
    }

    // MARK: - Private

    func drainPending() {
        let items: [PendingItem]
        pendingLock.lock()
        // When the test-only drain switch is off, leave the queue untouched and
        // emit nothing (tests inspect the queue, then re-enable and drain once).
        guard drainEnabled else {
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

        // Cooldown cleanup: remove entries older than currentTick - 64.
        // If table exceeds 4096 entries, clear it entirely (fail-safe).
        let currentTick = batchTick
        if lastPlayTickByAssetBucket.count > 4096 {
            lastPlayTickByAssetBucket.removeAll(keepingCapacity: true)
        } else {
            let expiryThreshold = currentTick >= 64 ? currentTick - 64 : 0
            lastPlayTickByAssetBucket = lastPlayTickByAssetBucket.filter { $0.value > expiryThreshold }
        }

        switch engineStartMode {
        case .disabled:
            return
        case .skipped:
            // Hardware-free: run VoiceAllocator to assign voiceIndex per item,
            // forward captured triples to the injectable sink, and emit
            // MixerTrace (with voiceIndex) via mixerSink.
            // AmbientBed items are NOT allocated a pool voice (looping beds
            // use ambientPlayers); voiceIndex stays nil for ambientBed.
            var ambientBiome: String? = nil
            var ambientVolume: Float = 1.0
            var hasAmbientBed = false
            // Per-batch release policy for deterministic occupancy: voices
            // allocated in .skipped mode have no real playback lifetime, so
            // release them all after the batch drains. This keeps the pool
            // deterministic across repeated batches.
            var allocatedVoiceIndices: [Int] = []

            for item in items {
                // Emit MixerTrace for ALL events (including ambientBed/ambientStop
                // which have voiceIndex = nil since they don't use pool voices).
                let allocation: VoiceAllocator.VoiceAllocation?
                if item.soundID == .ambientBed, let biome = item.biome {
                    ambientBiome = biome
                    ambientVolume = item.volume
                    hasAmbientBed = true
                    allocation = nil
                } else if item.soundID == .ambientStop {
                    allocation = nil
                } else {
                    // Retrigger cooldown check (per asset, per 16x16 bucket, by event tick)
                    let assetName = item.resolvedAssetName ?? assetNameForSoundID(item.soundID)
                    let bucket = bucketKey(for: item.position)
                    let cooldownKey = "\(assetName)|\(bucket)"
                    if let lastTick = lastPlayTickByAssetBucket[cooldownKey], item.tick < lastTick + 4 {
                        continue // suppress this item
                    }
                    lastPlayTickByAssetBucket[cooldownKey] = item.tick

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
                }
                router.sink?(item.soundID, item.volume, item.pan)

                // Emit MixerTrace with voiceIndex from allocation (nil for ambient).
                let trace = MixerTrace(
                    soundID: item.soundID,
                    bus: item.soundID.bus,
                    priority: item.soundID.priority,
                    voiceIndex: allocation?.voiceIndex,
                    tick: batchTick,
                    duckGain: 1.0,
                    effectiveVolume: item.volume
                )
                mixerSinkLock.withLock { _mixerSink?(trace) }
            }

            // Release all voices allocated during this batch for deterministic
            // per-batch occupancy in .skipped mode.
            for voiceIndex in allocatedVoiceIndices {
                voiceAllocator.release(voiceIndex)
            }

            // In .skipped mode, configure the mixer graph and start the engine so
            // ambientBed crossfade tests can create/connect players and inspect
            // player state (isPlaying, volume) just like .real mode.
            configureGraphIfNeeded()
            startIfNeeded()
            if hasAmbientBed, let biome = ambientBiome {
                handleAmbientBiomeChange(newBiome: biome, effectiveMusicVolume: ambientVolume)
            }
        case .real:
            guard !failed else { return }
            configureGraphIfNeeded()
            startIfNeeded()
            guard started else { return }

            // Handle ambientBed items separately (dual-layer with crossfade).
            var ambientBiome: String? = nil
            var ambientVolume: Float = 1.0
            var hasAmbientBed = false

            for item in items {
                switch item.soundID {
                case .ambientBed:
                    if let biome = item.biome {
                        ambientBiome = biome
                        ambientVolume = item.volume
                        hasAmbientBed = true
                    }
                case .ambientStop:
                    // Stop is handled by setting ambientBiome to nil and letting handleAmbientBiomeChange deal with it
                    // For now, treat as explicit stop: clear current ambient
                    ambientBiome = ""
                    ambientVolume = item.volume
                    hasAmbientBed = true
                default:
                    // Retrigger cooldown check (per asset, per 16x16 bucket, by event tick)
                    let assetName = item.resolvedAssetName ?? assetNameForSoundID(item.soundID)
                    let bucket = bucketKey(for: item.position)
                    let cooldownKey = "\(assetName)|\(bucket)"
                    if let lastTick = lastPlayTickByAssetBucket[cooldownKey], item.tick < lastTick + 4 {
                        continue // suppress this item
                    }
                    lastPlayTickByAssetBucket[cooldownKey] = item.tick

                    // Non-ambient items: allocate voice and schedule via pool.
                    let request = VoiceAllocator.VoiceRequest(
                        soundID: item.soundID,
                        bus: item.soundID.bus,
                        priority: item.soundID.priority,
                        tick: item.tick
                    )
                    if let allocation = voiceAllocator.allocate(request) {
                        schedule(request, allocation: allocation, volume: item.volume, pan: item.pan, buffer: item.buffer)
                    }
                    // If allocation is nil, the request is dropped (pool exhausted).
                }
            }

            // If we had ambientBed events, handle biome change (crossfade or steady state).
            if hasAmbientBed, let biome = ambientBiome {
                if biome.isEmpty {
                    // Explicit stop
                    if let current = currentAmbientBiome {
                        stopBiomePlayers(for: current)
                    }
                    currentAmbientBiome = nil
                    crossfadeTargetBiome = nil
                    crossfadeStep = 0
                    crossfadeOutgoingGain = 1.0
                    crossfadeIncomingGain = 0.0
                    crossfadeTickPending = false
                } else {
                    handleAmbientBiomeChange(newBiome: biome, effectiveMusicVolume: ambientVolume)
                }
            }
        }
    }

    /// Get asset name for a soundID (for cooldown key)
    private func assetNameForSoundID(_ soundID: AudioRouter.SoundID) -> String {
        switch soundID {
        case .explosionLow: return manifest["explosionLow"] ?? "explosion-low"
        case .explosionMedium: return manifest["explosionMedium"] ?? "explosion-medium"
        case .explosionHigh: return manifest["explosionHigh"] ?? "explosion-high"
        case .spellCast: return manifest["spellCast"] ?? "spell"
        case .creatureHurt: return manifest["creatureHurt"] ?? "creature-hurt"
        case .creatureDeath: return manifest["creatureDeath"] ?? "creature-death"
        case .materialContact: return manifest["materialContact"] ?? "material-contact"
        case .ambientBed: return manifest["ambientBed"] ?? "ambient-surface"
        case .ambientStop: return "ambient-stop"
        }
    }

    /// Bucket key for 16x16 cell buckets
    private func bucketKey(for position: CellPosition?) -> String {
        guard let pos = position else { return "none" }
        let bx = pos.x >> 4  // divide by 16, floor for negative
        let by = pos.y >> 4
        return "\(bx)|\(by)"
    }

    private func schedule(_ request: VoiceAllocator.VoiceRequest, allocation: VoiceAllocator.VoiceAllocation, volume: Float, pan: Float, buffer: AVAudioPCMBuffer?) {
        guard let buffer else { return }
        let voiceIndex = allocation.voiceIndex
        let player = voicePool[voiceIndex]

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
        player.scheduleBuffer(buffer, at: nil, options: options) { [weak self] in
            guard let self else { return }
            // Release the voice back to the allocator on the audio queue
            // when the buffer finishes playing. This keeps the pool from
            // monotonically filling and enables reuse.
            self.audioQueue.async { [weak self] in
                guard let self else { return }
                self.voiceAllocator.release(voiceIndex)
            }
        }
        if !player.isPlaying {
            player.play()
        }
    }

    private func mixerFor(_ soundID: AudioRouter.SoundID) -> AVAudioMixerNode? {
        switch soundID.bus {
        case .sfx: return sfxMixer
        case .ambient: return ambientMixer
        case .music: return musicMixer
        case .voice: return voiceMixer
        }
    }

    /// Schedule players for a biome slug (base + layer1) at the given music volume.
    /// Does NOT handle biome switching or crossfade logic — purely creates/reuses players
    /// and starts them with the provided volume. Called from handleAmbientBiomeChange.
    private func scheduleBiomePlayers(for slug: String, effectiveMusicVolume: Float) {
        // Get buffers for both layers (already loaded via buffer(for:) on tick thread).
        cacheLock.lock()
        let layers = musicBuffers[slug]
        let baseBuffer = layers?[0]
        let layer1Buffer = layers?[1]
        cacheLock.unlock()

        // Base buffer is required; layer1 is optional (degrade to base-only with log).
        guard let baseBuffer else {
            Logger.audio.error("Missing base music buffer for biome '\(slug)'")
            return
        }
        if layer1Buffer == nil {
            Logger.audio.error("Missing layer1 music buffer for biome '\(slug)' — playing base only")
        }

        // Create or reuse base player (layer 0).
        let finalBasePlayer: AVAudioPlayerNode
        if let existing = ambientPlayers[slug]?[0] {
            finalBasePlayer = existing
        } else {
            finalBasePlayer = AVAudioPlayerNode()
            engine.attach(finalBasePlayer)
            // Use the buffer's native format for the connection to avoid format mismatch.
            engine.connect(finalBasePlayer, to: musicMixer, format: baseBuffer.format)
            if ambientPlayers[slug] == nil {
                ambientPlayers[slug] = [:]
            }
            ambientPlayers[slug]![0] = finalBasePlayer
        }

        // Create or reuse layer1 player (layer 1).
        let finalLayer1Player: AVAudioPlayerNode?
        if let layer1Buffer = layer1Buffer {
            let player: AVAudioPlayerNode
            if let existing = ambientPlayers[slug]?[1] {
                player = existing
            } else {
                player = AVAudioPlayerNode()
                engine.attach(player)
                // Use the buffer's native format for the connection.
                engine.connect(player, to: musicMixer, format: layer1Buffer.format)
                if ambientPlayers[slug] == nil {
                    ambientPlayers[slug] = [:]
                }
                ambientPlayers[slug]![1] = player
            }
            finalLayer1Player = player
        } else {
            // Ensure any stale layer1 player is cleaned up
            if let old = ambientPlayers[slug]?[1] {
                old.stop()
                engine.detach(old)
                ambientPlayers[slug]?[1] = nil
            }
            finalLayer1Player = nil
        }

        // Schedule both buffers looping.
        finalBasePlayer.scheduleBuffer(baseBuffer, at: nil, options: [.loops], completionHandler: nil)
        if let layer1Player = finalLayer1Player, let layer1Buffer = layer1Buffer {
            layer1Player.scheduleBuffer(layer1Buffer, at: nil, options: [.loops], completionHandler: nil)
        }

        // Start both players if not already playing.
        if !finalBasePlayer.isPlaying {
            finalBasePlayer.play()
        }
        if let layer1Player = finalLayer1Player, !layer1Player.isPlaying {
            layer1Player.play()
        }

        // Note: volumes are set by caller (applyCrossfadeGains or direct call for steady state).
    }

    /// Stop and detach all players for a biome slug, removing the entry.
    private func stopBiomePlayers(for slug: String) {
        if let basePlayer = ambientPlayers[slug]?[0] {
            basePlayer.stop()
            engine.detach(basePlayer)
            ambientPlayers[slug]?[0] = nil
        }
        if let layer1Player = ambientPlayers[slug]?[1] {
            layer1Player.stop()
            engine.detach(layer1Player)
            ambientPlayers[slug]?[1] = nil
        }
        if ambientPlayers[slug]?.isEmpty == true {
            ambientPlayers.removeValue(forKey: slug)
        }
    }

    /// Handle an ambient biome change event. Called ONLY on audioQueue from drainPending.
    private func handleAmbientBiomeChange(newBiome: String, effectiveMusicVolume: Float) {
        let newSlug = biomeSlug(for: newBiome)
        lastKnownMusicVolume = effectiveMusicVolume

        // Case 1: Re-entry to current biome (steady state OR outgoing during crossfade).
        // No-op for crossfade state; just refresh volumes.
        if newSlug == currentAmbientBiome {
            if let basePlayer = ambientPlayers[newSlug]?[0] {
                basePlayer.volume = effectiveMusicVolume * 1.0
            }
            if let layer1Player = ambientPlayers[newSlug]?[1] {
                layer1Player.volume = effectiveMusicVolume * 0.0
            }
            return
        }

        // Case 2: Already crossfading to this target biome.
        if newSlug == crossfadeTargetBiome {
            // No-op: crossfade to this target is already in progress.
            return
        }

        // Case 3: Crossfade active (or first biome ever when currentAmbientBiome == nil).
        if crossfadeStep > 0 || currentAmbientBiome == nil {
            if let current = currentAmbientBiome {
                // Interrupt: stop the interrupted target's players immediately.
                if let target = crossfadeTargetBiome {
                    stopBiomePlayers(for: target)
                }
                // Reset crossfade state for fresh transition to new target.
                crossfadeTargetBiome = newSlug
                crossfadeStep = 0
                crossfadeOutgoingGain = 1.0
                crossfadeIncomingGain = 0.0
                // Start new target's players (base + layer1) with reset gains.
                scheduleBiomePlayers(for: newSlug, effectiveMusicVolume: effectiveMusicVolume)
                applyCrossfadeGains()
                // Ensure ticker is running.
                scheduleCrossfadeTick()
            } else {
                // First biome ever: no crossfade, start immediately at full gain.
                currentAmbientBiome = newSlug
                crossfadeStep = 0
                crossfadeOutgoingGain = 1.0
                crossfadeIncomingGain = 0.0
                scheduleBiomePlayers(for: newSlug, effectiveMusicVolume: effectiveMusicVolume)
                applyCrossfadeGains()
                return
            }
            return
        }

        // Case 4: Fresh crossfade (different biome, no crossfade active).
        // Start at step 0 (full outgoing, silent incoming); the first tick
        // advances to step 1 so a 120-step crossfade spans exactly 2 seconds.
        // If a previous crossfadeTargetBiome exists (e.g., from an interrupted-at-step-0
        // transition), stop its players to avoid orphaned looping.
        if let previousTarget = crossfadeTargetBiome,
           previousTarget != currentAmbientBiome,
           previousTarget != newSlug {
            stopBiomePlayers(for: previousTarget)
        }
        crossfadeTargetBiome = newSlug
        crossfadeStep = 0
        crossfadeOutgoingGain = 1.0
        crossfadeIncomingGain = 0.0
        // Schedule both current and target biome players.
        if let current = currentAmbientBiome {
            scheduleBiomePlayers(for: current, effectiveMusicVolume: effectiveMusicVolume)
        }
        scheduleBiomePlayers(for: newSlug, effectiveMusicVolume: effectiveMusicVolume)
        applyCrossfadeGains()
        scheduleCrossfadeTick()
    }

    /// Schedule the next crossfade tick on audioQueue (real mode only).
    private func scheduleCrossfadeTick() {
        guard engineStartMode == .real, !crossfadeTickPending, crossfadeStep < crossfadeTotalSteps else { return }
        crossfadeTickPending = true
        audioQueue.asyncAfter(deadline: .now() + crossfadeTickInterval) { [weak self] in
            self?.crossfadeTickPending = false
            self?.advanceCrossfade()
        }
    }

    /// Advance the crossfade by one step (1/60 s). Called from the ticker on audioQueue.
    private func advanceCrossfade() {
        guard crossfadeStep < crossfadeTotalSteps else { return }
        crossfadeStep += 1
        let p = Float(crossfadeStep) / Float(crossfadeTotalSteps)
        crossfadeOutgoingGain = cos(p * .pi / 2)
        crossfadeIncomingGain = sin(p * .pi / 2)
        applyCrossfadeGains()
        if crossfadeStep < crossfadeTotalSteps {
            scheduleCrossfadeTick()
        } else {
            completeCrossfade()
        }
    }

    /// Apply current crossfade gains to both biome's base players (layer 0).
    /// Layer1 players are kept at 0 gain during crossfade.
    private func applyCrossfadeGains() {
        let vol = lastKnownMusicVolume
        if let current = currentAmbientBiome,
           let basePlayer = ambientPlayers[current]?[0] {
            basePlayer.volume = vol * crossfadeOutgoingGain
        }
        if let target = crossfadeTargetBiome,
           let basePlayer = ambientPlayers[target]?[0] {
            basePlayer.volume = vol * crossfadeIncomingGain
        }
        // Layer1 players always at 0 during crossfade.
        if let current = currentAmbientBiome,
           let layer1Player = ambientPlayers[current]?[1] {
            layer1Player.volume = 0.0
        }
        if let target = crossfadeTargetBiome,
           let layer1Player = ambientPlayers[target]?[1] {
            layer1Player.volume = 0.0
        }
    }

    /// Complete the crossfade: stop outgoing biome, swap current, reset gains.
    private func completeCrossfade() {
        // Continuity check: outgoing ≈ 0, incoming ≈ 1 at step 120.
        assert(abs(crossfadeOutgoingGain) < 0.01, "Outgoing gain should be ~0 at completion, got \(crossfadeOutgoingGain)")
        assert(abs(crossfadeIncomingGain - 1.0) < 0.01, "Incoming gain should be ~1 at completion, got \(crossfadeIncomingGain)")

        // Stop and detach outgoing biome players.
        if let outgoing = currentAmbientBiome {
            stopBiomePlayers(for: outgoing)
        }
        // Swap current biome.
        currentAmbientBiome = crossfadeTargetBiome
        crossfadeTargetBiome = nil
        // Reset gains.
        crossfadeOutgoingGain = 1.0
        crossfadeIncomingGain = 0.0
        crossfadeStep = 0
        crossfadeTickPending = false
        // Set new current biome's base to full volume, layer1 to 0.
        if let current = currentAmbientBiome,
           let basePlayer = ambientPlayers[current]?[0] {
            basePlayer.volume = lastKnownMusicVolume * 1.0
        }
        if let current = currentAmbientBiome,
           let layer1Player = ambientPlayers[current]?[1] {
            layer1Player.volume = 0.0
        }
    }

    private func configureGraphIfNeeded() {
        guard !graphConfigured else { return }
        graphConfigured = true

        engine.attach(sfxMixer)
        engine.attach(ambientMixer)
        engine.attach(musicMixer)
        engine.attach(voiceMixer)
        engine.attach(masterMixer)
        engine.connect(sfxMixer, to: masterMixer, format: bufferFormat)
        engine.connect(ambientMixer, to: masterMixer, format: bufferFormat)
        engine.connect(musicMixer, to: masterMixer, format: bufferFormat)
        engine.connect(voiceMixer, to: masterMixer, format: bufferFormat)
        engine.connect(masterMixer, to: engine.mainMixerNode, format: bufferFormat)

        // Pre-attach all 128 voice pool nodes (connect to bus mixer on first use).
        voicePool = (0..<VoiceAllocator.voiceCount).map { _ in
            let node = AVAudioPlayerNode()
            engine.attach(node)
            return node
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
        [.explosionLow, .explosionMedium, .explosionHigh, .spellCast, .creatureHurt, .creatureDeath, .materialContact, .ambientBed, .ambientStop]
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
