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
/// Music is not event-driven: `setMusicCue(_:)` streams the loop region of at
/// most `openMusicFileCap` files and crossfades between cues.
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
/// event into one mono float32 44.1 kHz in-memory buffer at a sample offset
/// derived from the event tick, so `renderDeterministicBuffer()` is byte
/// identical for identical event sequences, and reports every mixed event to
/// `router.deterministicSink`.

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
        }
    }
}

/// Per-kind creature vocal buffers in the voice-pool format, built once at
/// `AudioEngine` init. A kind whose species file is missing holds the generic
/// buffer and asset name; a kind is absent only if the generic buffer is
/// missing too. `fallbacks` lists one line per fallback, naming the speciesId.
struct CreatureVocalTables {
    var hurt: [Creature.Kind: AVAudioPCMBuffer]
    var death: [Creature.Kind: AVAudioPCMBuffer]
    var hurtAssetNames: [Creature.Kind: String]
    var deathAssetNames: [Creature.Kind: String]
    var fallbacks: [String]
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
        let pan: Float
        let buffer: AVAudioPCMBuffer?
        let position: CellPosition?
        let tick: UInt64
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
    private static let openMusicFileCap = 4
    private static let musicChangeLogCapacity = 64

    let router: AudioRouter
    private let engineStartMode: EngineStartMode
    let assetLoader: AudioAssetLoading
    // Manifest: SoundID key → asset filename (without extension), loaded from
    // AudioManifest.json in the bundle. Fallback naming convention used if
    // the manifest is missing or lacks an entry.
    var manifest: [String: String] = [:]
    // Creature vocal buffers and cooldown asset names keyed by Creature.Kind.
    // Assigned once in init and never written afterwards, so play() reads it
    // from the tick thread without a lock and does no file I/O.
    private let creatureVocals: CreatureVocalTables
    // Manifest defaults: key → fallback asset name (e.g. "ambientBed" → "ambient-surface").
    private var manifestDefaults: [String: String] = [:]
    // Spell-specific buffers keyed by spellId (loaded on demand). Protected by
    // cacheLock since play() may call buffer(for:) from any thread.
    private var spellBuffers: [String: AVAudioPCMBuffer] = [:]
    // Loop regions by music asset name, from the manifest's `music` section.
    private let musicLoops: [String: MusicLoopRegion]
    // Protects spellBuffers against concurrent play() calls.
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

    // MARK: - Internal test accessors

    /// The underlying AVAudioEngine instance (for test introspection).
    internal var avEngine: AVAudioEngine { engine }

    /// Bus mixer nodes (for test introspection of graph connectivity).
    internal var sfxMixerNode: AVAudioMixerNode { sfxMixer }
    internal var ambientMixerNode: AVAudioMixerNode { ambientMixer }
    internal var musicMixerNode: AVAudioMixerNode { musicMixer }
    internal var voiceMixerNode: AVAudioMixerNode { voiceMixer }
    internal var masterMixerNode: AVAudioMixerNode { masterMixer }

    /// Creature vocal tables built at init (for test verification).
    internal var creatureVocalTablesForTesting: CreatureVocalTables { creatureVocals }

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

    /// Synchronously drain the pending buffer on the audio queue (for tests).
    internal func drainPendingForTesting() {
        audioQueue.sync { drainPending() }
    }

    /// Expose manifest for test verification (e.g., counting music keys).
    internal func manifestForTesting() -> [String: String] {
        manifest
    }

    /// Load an asset buffer for test verification .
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
    private var crossfadeTickPending: Bool = false
    private let crossfadeTotalSteps: Int = 120
    private let crossfadeTickInterval: TimeInterval = 1.0 / 60.0
    private var peakOpenMusicFileCount = 0
    private var musicChangeLog: [String] = []
    private var isInterrupted = false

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
    // Built once in init, before any play(). Key is (minRaw << 8 | maxRaw) for order independence.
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
         assetLoader: AudioAssetLoading = AudioAssetLoader(),
         deterministicSamplesPerTick: Int = 735) {
        precondition(deterministicSamplesPerTick >= 1,
                     "AudioEngine: deterministicSamplesPerTick must be >= 1, got \(deterministicSamplesPerTick)")
        self.router = router
        self.engineStartMode = engineStartMode
        self.assetLoader = assetLoader
        self.deterministicSamplesPerTick = deterministicSamplesPerTick
        let bundle = (assetLoader as? AudioAssetLoader)?.bundle ?? Bundle.main
        let manifest = Self.loadManifest(from: bundle)
        self.manifest = manifest
        self.manifestDefaults = Self.loadDefaults(from: bundle)
        self.musicLoops = Self.loadMusicLoops(from: bundle)

        // Build the creature vocal tables synchronously so play() never loads a
        // creature file; log each fallback once here rather than per event.
        self.creatureVocals = Self.buildCreatureVocalTables(manifest: manifest, loader: assetLoader)
        for line in creatureVocals.fallbacks {
            print("[AudioEngine] Creature vocal fallback: \(line)")
        }

        // Build contact buffer table synchronously so it's ready before any play()
        // calls from other threads.
        buildContactBufferTable()

        if engineStartMode == .real {
            setupAudioSession()
        }
        registerLifecycleObservers()
        router.setVolumeObserver { [weak self] in self?.refreshMusicVolume() }

        // Pre-warm the asset cache on audioQueue so the first play() never
        // blocks the fixed simulation tick on a synchronous file read/decode.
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

    private static func loadMusicLoops(from bundle: Bundle) -> [String: MusicLoopRegion] {
        guard let url = bundle.url(forResource: "AudioManifest", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["version"] as? Int == 2,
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
    }

    /// Build the contact buffer table for all material pairs.
    /// Called once in init before any play() calls from other threads.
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

    /// Build the per-kind creature vocal tables. Called once in init, before
    /// any play() call. A kind whose species key is missing from the manifest,
    /// or whose file does not load, gets the generic buffer and asset name and
    /// one line in `fallbacks`; if the generic buffer is missing too, the kind
    /// has no entry and play() takes its nil-buffer path.
    static func buildCreatureVocalTables(
        manifest: [String: String],
        loader: AudioAssetLoading
    ) -> CreatureVocalTables {
        var tables = CreatureVocalTables(hurt: [:], death: [:], hurtAssetNames: [:], deathAssetNames: [:], fallbacks: [])
        for isHurt in [true, false] {
            let buffers: WritableKeyPath<CreatureVocalTables, [Creature.Kind: AVAudioPCMBuffer]> = isHurt ? \.hurt : \.death
            let names: WritableKeyPath<CreatureVocalTables, [Creature.Kind: String]> = isHurt ? \.hurtAssetNames : \.deathAssetNames
            let genericName = genericCreatureVocalAsset(isHurt: isHurt, manifest: manifest)
            let genericBuffer = loader.load(named: genericName).flatMap(Self.convertToBufferFormat)
            for kind in Creature.Kind.allCases {
                let key = creatureVocalSpeciesKey(kind: kind, isHurt: isHurt)
                var assetName = genericName
                var buffer = genericBuffer
                var fallbackReason: String?
                if let speciesName = manifest[key] {
                    if let loaded = loader.load(named: speciesName) {
                        if let converted = Self.convertToBufferFormat(loaded) {
                            assetName = speciesName
                            buffer = converted
                        } else {
                            fallbackReason = "\(key) -> \(speciesName): unsupported format"
                        }
                    } else {
                        fallbackReason = "\(key) -> \(speciesName): missing file"
                    }
                } else {
                    fallbackReason = "\(key): missing manifest key"
                }
                if let fallbackReason {
                    let outcome = genericBuffer == nil
                        ? "generic '\(genericName)' missing too, silent"
                        : "using generic '\(genericName)'"
                    tables.fallbacks.append("\(fallbackReason); \(outcome)")
                }
                if let buffer {
                    tables[keyPath: buffers][kind] = buffer
                    tables[keyPath: names][kind] = assetName
                }
            }
        }
        return tables
    }

    /// Resolve a creature vocal asset name through the manifest: the species
    /// key `creatureHurt-<speciesId>` / `creatureDeath-<speciesId>`, else the
    /// generic key `creatureHurt` / `creatureDeath`, else the built-in name
    /// `creature-hurt` / `creature-death`.
    static func resolveCreatureVocalAsset(
        kind: Creature.Kind,
        isHurt: Bool,
        manifest: [String: String]
    ) -> String {
        manifest[creatureVocalSpeciesKey(kind: kind, isHurt: isHurt)]
            ?? genericCreatureVocalAsset(isHurt: isHurt, manifest: manifest)
    }

    private static func creatureVocalSpeciesKey(kind: Creature.Kind, isHurt: Bool) -> String {
        let prefix = isHurt ? "creatureHurt" : "creatureDeath"
        return "\(prefix)-\(species(for: kind).id)"
    }

    private static func genericCreatureVocalAsset(isHurt: Bool, manifest: [String: String]) -> String {
        isHurt
            ? manifest["creatureHurt"] ?? "creature-hurt"
            : manifest["creatureDeath"] ?? "creature-death"
    }

    /// Convert an AVAudioPCMBuffer from int16 CAF (44.1 kHz mono) to engine format
    /// (float32 44.1 kHz mono). Returns nil if conversion fails.
    private static func convertToBufferFormat(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        let targetFormat = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
        guard buffer.format.sampleRate == targetFormat.sampleRate,
              buffer.format.channelCount == targetFormat.channelCount else {
            return nil
        }
        // If already float32, return as-is
        if buffer.format.commonFormat == .pcmFormatFloat32 {
            return buffer
        }
        // Convert int16 to float32
        guard let converter = AVAudioConverter(from: buffer.format, to: targetFormat) else {
            return nil
        }
        let frameCount = buffer.frameLength
        guard let outBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: frameCount) else {
            return nil
        }
        var error: NSError?
        let inputBlock: AVAudioConverterInputBlock = { _, outStatus in
            outStatus.pointee = .haveData
            return buffer
        }
        converter.convert(to: outBuffer, error: &error, withInputFrom: inputBlock)
        if error != nil {
            return nil
        }
        return outBuffer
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
        // Resolve buffer for this event (spell specifics handled here).
        let buffer = buffer(for: event, soundID: soundID)

        // Missing asset → silent no-op with logged warning.
        // In .skipped mode, buffers aren't needed for sink path; only warn if asset missing.
        // ambientBed/ambientStop carry no buffer (music is streamed through
        // setMusicCue) and must always be enqueued.
        // creatureHurt/creatureDeath fallbacks were already logged once at init
        // when the vocal tables were built, so they are not logged here; this
        // keeps the tick thread free of per-event string interpolation.
        if buffer == nil && soundID != .ambientBed && soundID != .ambientStop {
            if soundID != .creatureHurt && soundID != .creatureDeath {
                logMissingAsset(event: event, soundID: soundID)
            }
            // .deterministic returns like .real so the rendered set of
            // events equals the set .real would play.
            if engineStartMode == .real || engineStartMode == .deterministic {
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

        let intensityScale: Float = {
            if case .materialContact(_, _, _, let intensity, _) = event {
                return Float(intensity) / 255.0
            }
            return 1.0
        }()
        let effectiveVolume = baseVolume * gain * intensityScale

        // Resolve asset name for cooldown key (used for materialContact and creature vocals).
        let resolvedAssetName: String?
        if case .materialContact(let mat, let sec?, _, _, _) = event {
            resolvedAssetName = resolveMaterialContactAssetPair(material: mat, secondaryMaterial: sec, manifest: manifest)
        } else if case .materialContact(let mat, nil, _, _, _) = event {
            resolvedAssetName = resolveMaterialContactAssetPair(material: mat, secondaryMaterial: mat, manifest: manifest)
        } else if case .creatureHurt(_, _, _, _, let kind, _) = event {
            resolvedAssetName = creatureVocals.hurtAssetNames[kind]
        } else if case .creatureDeath(_, _, _, let kind, _) = event {
            resolvedAssetName = creatureVocals.deathAssetNames[kind]
        } else {
            resolvedAssetName = nil
        }

        pendingLock.lock()
        let wasEmpty = pending.isEmpty
        pending.append(PendingItem(soundID: soundID, volume: effectiveVolume, pan: pan, buffer: buffer, position: event.position, tick: event.tick, resolvedAssetName: resolvedAssetName))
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

        if needsDrain {
            audioQueue.async { [weak self] in self?.drainPending() }
        }
    }

    /// Resolve the buffer for an event, handling spell specifics.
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

        case .ambientBed, .ambientStop:
            // Music is streamed through setMusicCue; no buffer.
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

        case .creatureHurt(_, _, _, _, let kind, _):
            // Init-built table: O(1) lookup, no file I/O, no key strings.
            return creatureVocals.hurt[kind]

        case .creatureDeath(_, _, _, let kind, _):
            return creatureVocals.death[kind]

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
            case .ambientBed, .ambientStop: fatalError("unreachable - handled above")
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

    /// Waits for every cue and volume change submitted so far.
    func flushMusicForTesting() {
        audioQueue.sync {}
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

    /// Re-reads the music volume from the router and applies it to the live tracks.
    func refreshMusicVolume() {
        audioQueue.async { [weak self] in
            guard let self else { return }
            self.lastKnownMusicVolume = self.router.effectiveVolume(for: .ambientBed)
            self.applyCrossfadeGains()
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

            for item in items {
                // Emit MixerTrace for ALL events (including ambientBed/ambientStop
                // which have voiceIndex = nil since they don't use pool voices).
                let allocation: VoiceAllocator.VoiceAllocation?
                if item.soundID == .ambientBed || item.soundID == .ambientStop {
                    allocation = nil
                } else {
                    guard passesRetriggerCooldown(item) else { continue }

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
            // tests can inspect graph state just like .real mode.
            configureGraphIfNeeded()
            startIfNeeded()
        case .deterministic:
            // Hardware-free mix: no graph, no engine, no VoiceAllocator. Each
            // item that passes the retrigger cooldown is mixed in full at an
            // offset derived from its event tick, never from the batch, so
            // batching on audioQueue cannot change the buffer.
            for item in items {
                switch item.soundID {
                case .ambientBed, .ambientStop:
                    // Looping music is not rendered; report it only.
                    router.deterministicSink?(item.soundID, item.volume, item.pan, item.tick, 1.0)
                default:
                    guard passesRetriggerCooldown(item) else { continue }
                    mixDeterministic(item)
                    // Doppler shift 1.0 is the neutral pitch multiplier.
                    router.deterministicSink?(item.soundID, item.volume, item.pan, item.tick, 1.0)
                }
            }
        case .real:
            guard !failed else { return }
            configureGraphIfNeeded()
            startIfNeeded()
            guard started else { return }

            for item in items {
                switch item.soundID {
                case .ambientBed, .ambientStop:
                    continue // music is driven by setMusicCue
                default:
                    guard passesRetriggerCooldown(item) else { continue }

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
        }
    }

    /// Adds `item`'s buffer (channel 0, times `item.volume`) into the
    /// deterministic mix at `(item.tick - firstTick) * deterministicSamplesPerTick`,
    /// where `firstTick` is the tick of the first item ever mixed. The storage
    /// doubles until the item fits; earlier samples are kept and the new
    /// region is zero. An item older than the first mixed tick would need a
    /// negative offset and is a precondition failure. Called ONLY on audioQueue.
    private func mixDeterministic(_ item: PendingItem) {
        guard let source = item.buffer else {
            preconditionFailure("AudioEngine.deterministic: \(item.soundID) at tick \(item.tick) reached the mix without a buffer")
        }
        guard source.format.commonFormat == .pcmFormatFloat32,
              source.format.channelCount >= 1,
              source.format.sampleRate == bufferFormat.sampleRate,
              let channels = source.floatChannelData else {
            preconditionFailure("AudioEngine.deterministic: \(item.soundID) buffer is not float32 PCM at \(bufferFormat.sampleRate) Hz (format \(source.format))")
        }
        let firstTick = deterministicFirstTick ?? item.tick
        deterministicFirstTick = firstTick
        guard item.tick >= firstTick else {
            preconditionFailure("AudioEngine.deterministic: \(item.soundID) at tick \(item.tick) precedes the first mixed tick \(firstTick); ticks must not run backwards within one engine")
        }
        let offset = Int(item.tick - firstTick) * deterministicSamplesPerTick
        let frames = Int(source.frameLength)
        let end = offset + frames

        if end > deterministicSamples.count {
            var capacity = max(deterministicSamples.count, Self.deterministicInitialCapacity)
            while capacity < end { capacity *= 2 }
            deterministicSamples.append(contentsOf: repeatElement(0, count: capacity - deterministicSamples.count))
        }

        let samples = channels[0]
        let volume = item.volume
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
    func renderDeterministicBuffer() -> AVAudioPCMBuffer? {
        guard engineStartMode == .deterministic else { return nil }
        return audioQueue.sync {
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

    /// Retrigger cooldown per asset and 16x16 bucket, measured in event ticks:
    /// records and accepts `item` unless the same key played less than 4 ticks
    /// before it. A tick earlier than the recorded one means the ticks restarted
    /// (a new run on this engine), so the item plays. The table is cleared when
    /// it exceeds 4096 keys. Called ONLY on audioQueue.
    private func passesRetriggerCooldown(_ item: PendingItem) -> Bool {
        let assetName = item.resolvedAssetName ?? assetNameForSoundID(item.soundID)
        let cooldownKey = "\(assetName)|\(bucketKey(for: item.position))"
        if let lastTick = lastPlayTickByAssetBucket[cooldownKey],
           item.tick >= lastTick, item.tick - lastTick < 4 {
            return false
        }
        if lastPlayTickByAssetBucket.count > 4096 {
            lastPlayTickByAssetBucket.removeAll(keepingCapacity: true)
        }
        lastPlayTickByAssetBucket[cooldownKey] = item.tick
        return true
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

    private var openMusicFileCount: Int {
        musicTracks.values.reduce(0) { $0 + $1.count }
    }

    private func applyMusicCue(_ cue: MusicCue) {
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
        if let openedTrack, started, !failed, !isInterrupted {
            startMusicTrack(openedTrack)
        }
        logMusicChange(cue.key)
        scheduleCrossfadeTick()
    }

    /// Drops the quietest live tracks until `fileCount` more files stay within
    /// the cap.
    private func makeRoomForMusicFiles(_ fileCount: Int) {
        while openMusicFileCount + fileCount > Self.openMusicFileCap,
              let quietest = musicTracks.keys.min(by: { crossfadeGain(for: $0) < crossfadeGain(for: $1) }) {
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
            guard let region = musicLoops[asset], let url = assetLoader.streamingURL(forMusic: asset) else {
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
        stepCrossfade()
        if crossfadeTargetKey != nil {
            scheduleCrossfadeTick()
        }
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

    /// Apply the crossfade gains to every track's base layer; layer1 stays at 0.
    private func applyCrossfadeGains() {
        for (key, track) in musicTracks {
            let volume = lastKnownMusicVolume * crossfadeGain(for: key)
            for (layer, stream) in track.enumerated() {
                stream.player.volume = layer == 0 ? volume : 0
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
        crossfadeTickPending = false
        applyCrossfadeGains()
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
        audioQueue.async { [weak self] in self?.pauseForInterruption() }
    }

    /// Interruption end → resume engine on the audio queue. No deadlock risk:
    /// handler only does `audioQueue.async`.
    func handleInterruptionEnded(shouldResume: Bool) {
        guard engineStartMode == .real else { return }
        guard shouldResume else { return }
        audioQueue.async { [weak self] in self?.resumeAfterInterruption() }
    }

    private func pauseForInterruption() {
        isInterrupted = true
        if started { engine.pause() }
    }

    private func resumeAfterInterruption() {
        isInterrupted = false
        guard !failed else { return }
        guard started else {
            // At launch, didBecomeActive fires before any sound plays, so the
            // graph is unconfigured. Starting an unconfigured engine crashes.
            guard graphConfigured else { return }
            startIfNeeded()
            if started { musicTracks.values.forEach(startMusicTrack) }
            return
        }
        // On macOS, isRunning is true even when paused. Stop first to ensure
        // a clean restart — AVAudioEngine.start() can crash if graph is in
        // an invalid state after pause/resume cycles.
        engine.stop()
        do {
            try engine.start()
            restartPlayersAfterEngineRestart()
        } catch {
            failed = true
            Logger.audio.error("AVAudioEngine restart failed: \(error.localizedDescription)")
        }
    }

    /// A player node that lived through `engine.stop()` still reports
    /// `isPlaying` but renders nothing, so every node is stopped (the next
    /// sound on a voice then calls `play()` again) and the music loops are
    /// started again at their current volumes. Called ONLY on audioQueue.
    private func restartPlayersAfterEngineRestart() {
        voicePool.forEach { $0.stop() }
        applyCrossfadeGains()
        musicTracks.values.forEach(startMusicTrack)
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

        static func info(_ message: String) {
            #if DEBUG
            print("[AudioEngine] \(message)")
            #endif
        }
    }
}
