import Foundation
import SimulationCore

/// Hardware-free audio routing layer.
///
/// Maps `AudioEvent` → `SoundID`, owns persisted volume/mute state, and
/// computes `effectiveVolume(for:)` at play time. No AVAudioEngine, no
/// actors, no queues — all mutable state is behind one `NSLock` so it can be
/// read synchronously from any thread (including the fixed simulation tick).
///
/// Conforms to `Sendable` via a plain `final class` with lock-protected state
/// (not `@MainActor`, not `ObservableObject`): the `AudioPlayback` contract
/// requires `play(_:)` to be callable synchronously from any thread, and a
/// `@MainActor` witness cannot be invoked synchronously off the main actor.
public final class AudioRouter: @unchecked Sendable {

    /// Audio bus classification for a sound. Four buses: sfx, ambient, music, voice.
    public enum Bus: String, CaseIterable, Sendable {
        case sfx
        case ambient
        case music
        case voice
    }

    public enum SoundID: Hashable, CaseIterable, Sendable {
        case explosionLow
        case explosionMedium
        case explosionHigh
        case spellCast
        case creatureHurt
        case creatureDeath
        case materialContact
        case ambientBed
        case ambientStop
        case playerHurt
        case playerDeath
        case goldPickup
        case flaskCollect
        case flaskPour
        case flaskThrow
        case spellHit

        /// Which bus this sound routes to. `ambientBed`/`ambientStop` → `.music`;
        /// everything else → `.sfx`.
        public var bus: Bus {
            switch self {
            case .ambientBed, .ambientStop: return .music
            default: return .sfx
            }
        }

        /// Mixing priority (0..255), higher = more important. Voice allocation
        /// compares it when every voice is busy. Values chosen per-case below.
        public var priority: UInt8 {
            switch self {
            case .explosionHigh: return 255
            case .explosionMedium: return 200
            case .explosionLow: return 150
            case .spellCast: return 180
            case .creatureDeath: return 160
            case .creatureHurt: return 140
            case .materialContact: return 100
            case .ambientBed: return 50
            case .ambientStop: return 50
            case .playerDeath: return 250
            case .playerHurt: return 230
            case .spellHit: return 170
            case .flaskThrow: return 130
            case .goldPickup: return 120
            case .flaskCollect: return 110
            case .flaskPour: return 110
            }
        }

        /// Whether playing this sound ducks the music, ambient and voice buses.
        /// Only the loud explosions do: contacts, spells and vocals repeat
        /// continuously in a busy cave and would hold the music down.
        public var triggersDucking: Bool {
            switch self {
            case .explosionMedium, .explosionHigh: return true
            case .explosionLow: return false
            case .spellCast: return false
            case .creatureHurt: return false
            case .creatureDeath: return false
            case .materialContact: return false
            case .ambientBed: return false
            case .ambientStop: return false
            case .playerHurt: return false
            case .playerDeath: return false
            case .goldPickup: return false
            case .flaskCollect: return false
            case .flaskPour: return false
            case .flaskThrow: return false
            case .spellHit: return false
            }
        }

        /// Gain this sound adds to the music intensity: drained combat sounds
        /// drive the second music layer.
        public var musicIntensityContribution: Float {
            switch self {
            case .explosionHigh: return 0.5
            case .explosionMedium: return 0.3
            case .creatureDeath: return 0.3
            case .creatureHurt: return 0.2
            case .explosionLow: return 0
            case .spellCast: return 0
            case .materialContact: return 0
            case .ambientBed: return 0
            case .ambientStop: return 0
            case .playerHurt: return 0
            case .playerDeath: return 0
            case .goldPickup: return 0
            case .flaskCollect: return 0
            case .flaskPour: return 0
            case .flaskThrow: return 0
            case .spellHit: return 0
            }
        }
    }

    /// Storage for persisted volume/mute settings. Inject an in-memory fake
    /// for tests so real `UserDefaults` is never touched.
    public protocol AudioSettingsStorage {
        func float(forKey key: String) -> Float
        func bool(forKey key: String) -> Bool
        func set(_ value: Float, forKey key: String)
        func set(_ value: Bool, forKey key: String)
        func registerFloatDefaults(_ defaults: [String: Float])
        func registerBoolDefaults(_ defaults: [String: Bool])
    }

    // Persistence keys — namespaced to avoid collision with other keys.
    private enum Keys {
        static let masterVolume = "noirpx.audio.masterVolume"
        static let sfxVolume = "noirpx.audio.sfxVolume"
        static let musicVolume = "noirpx.audio.musicVolume"
        static let ambientVolume = "noirpx.audio.ambientVolume"
        static let voiceVolume = "noirpx.audio.voiceVolume"
        static let muted = "noirpx.audio.muted"
    }

    // Defaults for a fresh install (never silent — fixes the silent-default bug).
    private enum Defaults {
        static let masterVolume: Float = 1.0
        static let sfxVolume: Float = 1.0
        static let musicVolume: Float = 1.0
        static let ambientVolume: Float = 1.0
        static let voiceVolume: Float = 1.0
        static let muted = false
    }

    /// Injectable test sink: captures `(soundID, effectiveVolume, pan)` triples.
    /// `AudioEngine.drainPending` invokes this in `.skipped` mode. Production
    /// leaves it `nil` and uses real AVAudioEngine scheduling instead.
    private var _sink: (@Sendable (SoundID, Float, Float) -> Void)?

    public var sink: (@Sendable (SoundID, Float, Float) -> Void)? {
        get { lock.withLock { _sink } }
        set { lock.withLock { _sink = newValue } }
    }

    /// Injectable trace for `.deterministic` mode: captures
    /// `(soundID, effectiveVolume, pan, eventTick, dopplerShift)` for every
    /// event `AudioEngine.drainPending` mixes into the deterministic buffer,
    /// and for every ambient bed/stop control event (which is not mixed).
    /// `dopplerShift` is the pitch multiplier the event was mixed at (`mix3D`
    /// at play time; `1.0` for ambient bed and stop events). Production leaves
    /// it `nil`.
    private var _deterministicSink: (@Sendable (SoundID, Float, Float, UInt64, Float) -> Void)?

    public var deterministicSink: (@Sendable (SoundID, Float, Float, UInt64, Float) -> Void)? {
        get { lock.withLock { _deterministicSink } }
        set { lock.withLock { _deterministicSink = newValue } }
    }

    private let storage: AudioSettingsStorage
    private let lock = NSLock()

    private var volumeObserver: (@Sendable () -> Void)?

    // Clamped 0...1. Read/written under `lock`.
    private var _masterVolume: Float
    private var _sfxVolume: Float
    private var _musicVolume: Float
    private var _ambientVolume: Float
    private var _voiceVolume: Float
    private var _muted: Bool

    /// `startMuted` non-nil overrides the saved mute setting for this router
    /// and writes nothing to storage.
    public init(storage: AudioSettingsStorage, startMuted: Bool? = nil) {
        self.storage = storage
        storage.registerFloatDefaults([
            Keys.masterVolume: Defaults.masterVolume,
            Keys.sfxVolume: Defaults.sfxVolume,
            Keys.musicVolume: Defaults.musicVolume,
            Keys.ambientVolume: Defaults.ambientVolume,
            Keys.voiceVolume: Defaults.voiceVolume,
        ])
        storage.registerBoolDefaults([Keys.muted: Defaults.muted])
        self._masterVolume = Self.clamp(storage.float(forKey: Keys.masterVolume))
        self._sfxVolume = Self.clamp(storage.float(forKey: Keys.sfxVolume))
        self._musicVolume = Self.clamp(storage.float(forKey: Keys.musicVolume))
        self._ambientVolume = Self.clamp(storage.float(forKey: Keys.ambientVolume))
        self._voiceVolume = Self.clamp(storage.float(forKey: Keys.voiceVolume))
        self._muted = startMuted ?? storage.bool(forKey: Keys.muted)
    }

    // MARK: - Launch override

    static let mutedArgument = "--muted"
    static let soundArgument = "--sound"
    static let mutedEnvironmentKey = "NOIRPX_MUTED"

    /// The mute state this launch asks for, or nil to use the saved setting.
    /// `--muted` and `--sound` beat `NOIRPX_MUTED` (`1` or `0`); with both
    /// arguments the launch is muted, as it is for any other variable value,
    /// which is also reported through `warn`.
    static func startMutedOverride(arguments: [String],
                                   environment: [String: String],
                                   warn: (String) -> Void) -> Bool? {
        if arguments.contains(mutedArgument) { return true }
        if arguments.contains(soundArgument) { return false }
        switch environment[mutedEnvironmentKey] {
        case nil: return nil
        case "1": return true
        case "0": return false
        case let value?:
            warn("Noirpx: \(mutedEnvironmentKey) must be 1 or 0, got \"\(value)\"; starting muted.")
            return true
        }
    }

    // MARK: - Volume / mute (public API, thread-safe)

    public var masterVolume: Float { lock.withLock { _masterVolume } }
    public var sfxVolume: Float { lock.withLock { _sfxVolume } }
    public var musicVolume: Float { lock.withLock { _musicVolume } }
    public var ambientVolume: Float { lock.withLock { _ambientVolume } }
    public var voiceVolume: Float { lock.withLock { _voiceVolume } }
    public var isMuted: Bool { lock.withLock { _muted } }

    public func setMasterVolume(_ volume: Float) {
        let clamped = Self.clamp(volume)
        lock.withLock { _masterVolume = clamped }
        storage.set(clamped, forKey: Keys.masterVolume)
        notifyVolumeObserver()
    }

    public func setSfxVolume(_ volume: Float) {
        let clamped = Self.clamp(volume)
        lock.withLock { _sfxVolume = clamped }
        storage.set(clamped, forKey: Keys.sfxVolume)
        notifyVolumeObserver()
    }

    public func setMusicVolume(_ volume: Float) {
        let clamped = Self.clamp(volume)
        lock.withLock { _musicVolume = clamped }
        storage.set(clamped, forKey: Keys.musicVolume)
        notifyVolumeObserver()
    }

    public func setAmbientVolume(_ volume: Float) {
        let clamped = Self.clamp(volume)
        lock.withLock { _ambientVolume = clamped }
        storage.set(clamped, forKey: Keys.ambientVolume)
        notifyVolumeObserver()
    }

    public func setVoiceVolume(_ volume: Float) {
        let clamped = Self.clamp(volume)
        lock.withLock { _voiceVolume = clamped }
        storage.set(clamped, forKey: Keys.voiceVolume)
        notifyVolumeObserver()
    }

    /// Saves only a change, so mirroring a launch override back here leaves
    /// the saved setting alone.
    public func setMuted(_ muted: Bool) {
        let changed = lock.withLock {
            let changed = _muted != muted
            _muted = muted
            return changed
        }
        if changed {
            storage.set(muted, forKey: Keys.muted)
        }
        notifyVolumeObserver()
    }

    /// Sets the single observer called after any volume or mute change, on the
    /// thread that made the change and outside the lock.
    func setVolumeObserver(_ observer: @escaping @Sendable () -> Void) {
        lock.withLock { volumeObserver = observer }
    }

    private func notifyVolumeObserver() {
        lock.withLock { volumeObserver }?()
    }

    /// Computes the effective volume for a `SoundID` at play time, under the
    /// lock, so the value enqueued with the event is the value in effect when
    /// the event arrived. `muted` → 0.
    public func effectiveVolume(for soundID: SoundID) -> Float {
        lock.withLock {
            guard !_muted else { return 0 }
            let channel: Float
            switch soundID.bus {
            case .sfx: channel = _sfxVolume
            case .ambient: channel = _ambientVolume
            case .music: channel = _musicVolume
            case .voice: channel = _voiceVolume
            }
            return Self.clamp(_masterVolume * channel)
        }
    }

    // MARK: - Event → SoundID mapping (pure, deterministic)

    /// Maps an `AudioEvent` to a `SoundID`. Explosion power is bucketed here;
    /// raw power is not stored on `SoundID`.
    public func soundID(for event: AudioEvent) -> SoundID {
        switch event {
        case .explosion(_, let power, _, _):
            if power < 100 { return .explosionLow }
            if power < 300 { return .explosionMedium }
            return .explosionHigh
        case .spellCast: return .spellCast
        case .creatureHurt: return .creatureHurt
        case .creatureDeath: return .creatureDeath
        case .materialContact: return .materialContact
        case .ambientBed: return .ambientBed
        case .ambientStop: return .ambientStop
        case .playerHurt: return .playerHurt
        case .playerDeath: return .playerDeath
        case .goldPickup: return .goldPickup
        case .flaskCollect: return .flaskCollect
        case .flaskPour: return .flaskPour
        case .flaskThrow: return .flaskThrow
        case .spellHit: return .spellHit
        }
    }

    // MARK: - Private

    private static func clamp(_ v: Float) -> Float {
        v < 0 ? 0 : v > 1 ? 1 : v
    }
}

/// `UserDefaults`-backed `AudioSettingsStorage` for production.
final class UserDefaultsStorage: AudioRouter.AudioSettingsStorage, @unchecked Sendable {
    private let defaults: UserDefaults

    init(_ defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func float(forKey key: String) -> Float { defaults.float(forKey: key) }
    func bool(forKey key: String) -> Bool { defaults.bool(forKey: key) }
    func set(_ value: Float, forKey key: String) { defaults.set(value, forKey: key) }
    func set(_ value: Bool, forKey key: String) { defaults.set(value, forKey: key) }
    func registerFloatDefaults(_ defaults: [String: Float]) {
        self.defaults.register(defaults: defaults.mapValues { $0 })
    }
    func registerBoolDefaults(_ defaults: [String: Bool]) {
        self.defaults.register(defaults: defaults.mapValues { $0 })
    }
}

/// In-memory `AudioSettingsStorage` for tests and headless runs. Never touches real defaults.
final class InMemoryAudioSettingsStorage: AudioRouter.AudioSettingsStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var floats: [String: Float] = [:]
    private var bools: [String: Bool] = [:]

    func float(forKey key: String) -> Float { lock.withLock { floats[key] ?? 0 } }
    func bool(forKey key: String) -> Bool { lock.withLock { bools[key] ?? false } }
    func set(_ value: Float, forKey key: String) { lock.withLock { floats[key] = value } }
    func set(_ value: Bool, forKey key: String) { lock.withLock { bools[key] = value } }
    func registerFloatDefaults(_ defaults: [String: Float]) {
        lock.withLock {
            for (key, value) in defaults where floats[key] == nil {
                floats[key] = value
            }
        }
    }
    func registerBoolDefaults(_ defaults: [String: Bool]) {
        lock.withLock {
            for (key, value) in defaults where bools[key] == nil {
                bools[key] = value
            }
        }
    }
}
