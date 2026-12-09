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

    // Music player nodes keyed by biome slug + layer (0 = base, 1 = layer1).
    // Accessed ONLY on audioQueue (in handleAmbientBiomeChange and related).
    private var ambientPlayers: [String: [Int: AVAudioPlayerNode]] = [:]
    // Current biome slug for ambientBed (to detect changes).
    // Accessed ONLY on audioQueue.
    private var currentAmbientBiome: String? = nil

    // Crossfade state (accessed ONLY on audioQueue).
    private var crossfadeTargetBiome: String? = nil
    private var crossfadeStep: Int = 0
    // Gain of each audible biome when the running crossfade started; the steady
    // state is [current: 1].
    private var crossfadeStartGains: [String: Float] = [:]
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
        // Resolve buffer for this event (spell/ambient specifics handled here).
        let buffer = buffer(for: event, soundID: soundID)

        // Missing asset → silent no-op with logged warning.
        // In .skipped mode, buffers aren't needed for sink path; only warn if asset missing.
        // ambientStop is a control event: it has no asset and must always be enqueued.
        // creatureHurt/creatureDeath fallbacks were already logged once at init
        // when the vocal tables were built, so they are not logged here; this
        // keeps the tick thread free of per-event string interpolation.
        if buffer == nil {
            if soundID == .ambientStop {
                // Control event: enqueue without logging a missing asset.
            } else {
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
        // Resolve asset name for cooldown key (used for materialContact and creature vocals).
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
        } else if case .creatureHurt(_, _, _, _, let kind, _) = event {
            biome = nil
            resolvedAssetName = creatureVocals.hurtAssetNames[kind]
        } else if case .creatureDeath(_, _, _, let kind, _) = event {
            biome = nil
            resolvedAssetName = creatureVocals.deathAssetNames[kind]
        } else {
            biome = nil
            resolvedAssetName = nil
        }

        pendingLock.lock()
        let wasEmpty = pending.isEmpty
        pending.append(PendingItem(soundID: soundID, volume: effectiveVolume, pan: pan, buffer: buffer, position: event.position, tick: event.tick, biome: biome, resolvedAssetName: resolvedAssetName))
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
            let outgoing = currentAmbientBiome.map { crossfadeGain(for: $0) } ?? 1.0
            let incoming = crossfadeTargetBiome.map { crossfadeGain(for: $0) } ?? 0.0
            result = (crossfadeTargetBiome, crossfadeStep, outgoing, incoming)
        }
        return result
    }

    /// Synchronously advance crossfade by one step (for .skipped mode tests).
    /// Must be called on audioQueue or via audioQueue.sync.
    func advanceCrossfadeForTesting() {
        audioQueue.sync { stepCrossfade() }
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
            // ambientBed crossfade tests can create/connect players and inspect
            // player state (isPlaying, volume) just like .real mode.
            configureGraphIfNeeded()
            startIfNeeded()
            if hasAmbientBed, let biome = ambientBiome {
                handleAmbientBiomeChange(newBiome: biome, effectiveMusicVolume: ambientVolume)
            }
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

            // If we had ambientBed events, handle biome change (crossfade or steady state).
            if hasAmbientBed, let biome = ambientBiome {
                if biome.isEmpty {
                    // Explicit stop
                    for slug in Array(ambientPlayers.keys) {
                        stopBiomePlayers(for: slug)
                    }
                    currentAmbientBiome = nil
                    crossfadeTargetBiome = nil
                    crossfadeStartGains = [:]
                    crossfadeStep = 0
                    crossfadeTickPending = false
                } else {
                    handleAmbientBiomeChange(newBiome: biome, effectiveMusicVolume: ambientVolume)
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

        // Re-entry to the current biome (steady state, or outgoing during a
        // crossfade): the crossfade is unchanged; only the music volume refreshes.
        if newSlug == currentAmbientBiome {
            applyCrossfadeGains()
            return
        }

        // Already crossfading to this biome.
        if newSlug == crossfadeTargetBiome { return }

        guard let current = currentAmbientBiome else {
            // First biome ever: no crossfade, start at full gain.
            currentAmbientBiome = newSlug
            crossfadeStartGains = [newSlug: 1.0]
            crossfadeStep = 0
            scheduleBiomePlayers(for: newSlug, effectiveMusicVolume: effectiveMusicVolume)
            applyCrossfadeGains()
            return
        }

        // New crossfade, also when it interrupts a running one: every audible biome
        // fades from its present gain, so no volume jumps. A biome still at zero
        // (interrupted before its first step) is stopped.
        var startGains: [String: Float] = [:]
        for slug in Set(ambientPlayers.keys).union([current]) {
            let gain = crossfadeGain(for: slug)
            if gain > 0 {
                startGains[slug] = gain
            } else if slug != newSlug {
                stopBiomePlayers(for: slug)
            }
        }
        crossfadeStartGains = startGains
        crossfadeTargetBiome = newSlug
        crossfadeStep = 0
        scheduleBiomePlayers(for: current, effectiveMusicVolume: effectiveMusicVolume)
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
        stepCrossfade()
        if crossfadeTargetBiome != nil {
            scheduleCrossfadeTick()
        }
    }

    private func stepCrossfade() {
        guard crossfadeTargetBiome != nil, crossfadeStep < crossfadeTotalSteps else { return }
        crossfadeStep += 1
        applyCrossfadeGains()
        if crossfadeStep >= crossfadeTotalSteps {
            completeCrossfade()
        }
    }

    /// Equal-power gain of a biome at the current step. Fading biomes follow
    /// start·cos; the target adds sin², so it rises from its own start gain to 1
    /// and the squared gains of all biomes keep summing to 1.
    private func crossfadeGain(for slug: String) -> Float {
        let angle = Float(crossfadeStep) / Float(crossfadeTotalSteps) * .pi / 2
        let fading = (crossfadeStartGains[slug] ?? 0) * cos(angle)
        let rising = slug == crossfadeTargetBiome ? sin(angle) : 0
        return (fading * fading + rising * rising).squareRoot()
    }

    /// Apply the crossfade gains to every biome's base player (layer 0).
    /// Layer1 players are kept at 0.
    private func applyCrossfadeGains() {
        for (slug, players) in ambientPlayers {
            players[0]?.volume = lastKnownMusicVolume * crossfadeGain(for: slug)
            players[1]?.volume = 0.0
        }
    }

    /// Complete the crossfade: stop every other biome and make the target current.
    private func completeCrossfade() {
        guard let target = crossfadeTargetBiome else { return }
        for slug in Array(ambientPlayers.keys) where slug != target {
            stopBiomePlayers(for: slug)
        }
        currentAmbientBiome = target
        crossfadeTargetBiome = nil
        crossfadeStartGains = [target: 1.0]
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
                self.restartPlayersAfterEngineRestart()
            } catch {
                self.failed = true
                Logger.audio.error("AVAudioEngine restart failed: \(error.localizedDescription)")
            }
        }
    }

    /// A player node that lived through `engine.stop()` still reports
    /// `isPlaying` but renders nothing, so every node is stopped (the next
    /// sound on a voice then calls `play()` again) and the music loops are
    /// scheduled again at their current volumes. Called ONLY on audioQueue.
    private func restartPlayersAfterEngineRestart() {
        voicePool.forEach { $0.stop() }
        for (slug, layers) in ambientPlayers {
            layers.values.forEach { $0.stop() }
            scheduleBiomePlayers(for: slug, effectiveMusicVolume: lastKnownMusicVolume)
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
