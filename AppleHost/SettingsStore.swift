import Foundation
import SimulationCore

// MARK: - SettingsStorage Protocol

/// Storage abstraction for `SettingsStore` persistence.
/// `UserDefaultsSettingsStorage` is used in production; in-memory fakes in tests.
public protocol SettingsStorage: Sendable {
    func bool(forKey key: String) -> Bool
    func integer(forKey key: String) -> Int
    func float(forKey key: String) -> Float
    func string(forKey key: String) -> String?
    func data(forKey key: String) -> Data?
    func array(forKey key: String) -> [Any]?
    func dictionary(forKey key: String) -> [String: Any]?
    func set(_ value: Bool, forKey key: String)
    func set(_ value: Int, forKey key: String)
    func set(_ value: Float, forKey key: String)
    func set(_ value: String?, forKey key: String)
    func set(_ value: Data?, forKey key: String)
    func set(_ value: [Any]?, forKey key: String)
    func set(_ value: [String: Any]?, forKey key: String)
    func registerDefaults(_ defaults: [String: Any])
}

// MARK: - GraphicsSettingsSink (non-Sendable, @MainActor)

/// Sink for graphics settings application on the main thread.
/// MetalRenderer conforms to this. Kept non-Sendable so @MainActor call
/// sites (GameModel, HostView) pass Swift 6 region isolation.
@MainActor
public protocol GraphicsSettingsSink: AnyObject {
    func setVsync(_ enabled: Bool)
    func setFPSCap(_ cap: Int)
}

// MARK: - SettingsStore

/// Unified settings store for non-audio settings (graphics, controls, accessibility)
/// plus audio delegation to `AudioRouter`.
/// Thread-safe via `NSLock`; `@unchecked Sendable` like `AudioRouter`.
public final class SettingsStore: @unchecked Sendable {

    // MARK: - Keys & Defaults

    /// Defaults key of the streamed-run start; headless mode sets it from
    /// `--streamed-run`.
    static let streamedRunKey = "noirpx.settings.debug.streamedRun"

    private enum Keys {
        static let vsync        = "noirpx.settings.graphics.vsync"
        static let fpsCap       = "noirpx.settings.graphics.fpsCap"
        static let pixelLook    = "noirpx.settings.graphics.pixelLook"
        static let remap        = "noirpx.settings.controls.remap"
        static let textScale    = "noirpx.settings.accessibility.textScale"
        static let reducedMotion = "noirpx.settings.accessibility.reducedMotion"
        static let highContrast = "noirpx.settings.accessibility.highContrast"
        static let colorblind   = "noirpx.settings.accessibility.colorblindMode"
        static let streamedRun  = SettingsStore.streamedRunKey
    }

    private enum Defaults {
        static let vsync        = true
        static let fpsCap       = 60
        static let pixelLook    = true
        static let textScale: Float = 1.0
        static let reducedMotion = false
        static let highContrast = false
        static let colorblind   = "none"
    }

    // MARK: - State

    private let storage: SettingsStorage
    private let lock = NSLock()
    private let audioRouter: AudioRouter

    // Graphics
    private var _vsyncEnabled: Bool
    private var _fpsCap: Int
    private var _pixelLook: Bool

    // Controls
    private var _remap: [String: String]

    // Accessibility
    private var _textScale: Float
    private var _reducedMotion: Bool
    private var _highContrast: Bool
    private var _colorblindMode: String

    // Debug
    /// Start of the streamed run every run start uses, from the
    /// `noirpx.settings.debug.streamedRun` key read once at init (e.g. the
    /// launch argument `-noirpx.settings.debug.streamedRun spawn`). Nil (the
    /// default) keeps the Cave Run.
    public let streamedRunStart: StreamedRun.Start?

    // MARK: - Init

    public init(storage: SettingsStorage, audioRouter: AudioRouter) {
        self.storage = storage
        self.audioRouter = audioRouter

        storage.registerDefaults([
            Keys.vsync:        Defaults.vsync,
            Keys.fpsCap:       Defaults.fpsCap,
            Keys.pixelLook:    Defaults.pixelLook,
            Keys.textScale:    Defaults.textScale,
            Keys.reducedMotion: Defaults.reducedMotion,
            Keys.highContrast:  Defaults.highContrast,
            Keys.colorblind:    Defaults.colorblind,
            // remap has no default entry (empty = unset)
        ])

        // Read persisted values (single-threaded init; no lock needed here).
        // Clamp on read in case of corrupt/out-of-range persisted values.
        let rawFps = storage.integer(forKey: Keys.fpsCap)
        let rawScale = storage.float(forKey: Keys.textScale)
        _vsyncEnabled     = storage.bool(forKey: Keys.vsync)
        _fpsCap           = max(30, min(240, rawFps))
        _pixelLook        = storage.bool(forKey: Keys.pixelLook)
        _remap            = (storage.dictionary(forKey: Keys.remap) as? [String: String]) ?? [:]
        _textScale        = max(0.5, min(3.0, rawScale))
        _reducedMotion    = storage.bool(forKey: Keys.reducedMotion)
        _highContrast     = storage.bool(forKey: Keys.highContrast)
        _colorblindMode   = storage.string(forKey: Keys.colorblind) ?? Defaults.colorblind
        streamedRunStart  = Self.parseStreamedRunStart(storage.string(forKey: Keys.streamedRun))
    }

    /// Parses the streamed-run key: `spawn`, `corridor:<depth>` (depth in
    /// `StreamedRun.corridorStartDepths`) or `gallery:<band>` (band in
    /// `0..<StreamedWorldGenerator.bandCount`). Anything else, including an
    /// out-of-range number, is nil (Cave Run).
    public static func parseStreamedRunStart(_ raw: String?) -> StreamedRun.Start? {
        guard let raw else { return nil }
        if raw == "spawn" { return .spawnPad }
        let parts = raw.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let value = Int(parts[1]) else { return nil }
        switch parts[0] {
        case "corridor":
            return StreamedRun.corridorStartDepths.contains(value) ? .corridor(depth: value) : nil
        case "gallery":
            return (0..<StreamedWorldGenerator.bandCount).contains(value) ? .gallery(band: value) : nil
        default:
            return nil
        }
    }

    // MARK: - Graphics (public, thread-safe)

    public var vsyncEnabled: Bool { lock.withLock { _vsyncEnabled } }
    public var fpsCap: Int       { lock.withLock { _fpsCap } }
    public var pixelLook: Bool   { lock.withLock { _pixelLook } }

    public func setVsync(_ enabled: Bool) {
        lock.withLock { _vsyncEnabled = enabled }
        storage.set(enabled, forKey: Keys.vsync)
    }

    public func setFPSCap(_ cap: Int) {
        let clamped = max(30, min(240, cap))
        lock.withLock { _fpsCap = clamped }
        storage.set(clamped, forKey: Keys.fpsCap)
    }

    public func setPixelLook(_ look: Bool) {
        lock.withLock { _pixelLook = look }
        storage.set(look, forKey: Keys.pixelLook)
    }

    // MARK: - Controls

    public var remap: [String: String] { lock.withLock { _remap } }

    public func setRemap(_ map: [String: String]) {
        lock.withLock { _remap = map }
        storage.set(map, forKey: Keys.remap)
    }

    // MARK: - Accessibility

    public var textScale: Float      { lock.withLock { _textScale } }
    public var reducedMotion: Bool   { lock.withLock { _reducedMotion } }
    public var highContrast: Bool    { lock.withLock { _highContrast } }
    public var colorblindMode: String { lock.withLock { _colorblindMode } }

    public func setTextScale(_ scale: Float) {
        let clamped = max(0.5, min(3.0, scale))
        lock.withLock { _textScale = clamped }
        storage.set(clamped, forKey: Keys.textScale)
    }

    public func setReducedMotion(_ enabled: Bool) {
        lock.withLock { _reducedMotion = enabled }
        storage.set(enabled, forKey: Keys.reducedMotion)
    }

    public func setHighContrast(_ enabled: Bool) {
        lock.withLock { _highContrast = enabled }
        storage.set(enabled, forKey: Keys.highContrast)
    }

    public func setColorblindMode(_ mode: String) {
        lock.withLock { _colorblindMode = mode }
        storage.set(mode, forKey: Keys.colorblind)
    }

    // MARK: - Audio delegation (no local copy; forwards to AudioRouter)

    /// All audio persistence flows through AudioRouter's own storage.
    /// These setters forward to AudioRouter, which writes its storage.
    public func setMasterVolume(_ v: Float)  { audioRouter.setMasterVolume(v) }
    public func setSfxVolume(_ v: Float)     { audioRouter.setSfxVolume(v) }
    public func setMusicVolume(_ v: Float)   { audioRouter.setMusicVolume(v) }
    public func setMuted(_ muted: Bool)      { audioRouter.setMuted(muted) }

    public var masterVolume: Float  { audioRouter.masterVolume }
    public var sfxVolume: Float     { audioRouter.sfxVolume }
    public var musicVolume: Float   { audioRouter.musicVolume }
    public var isMuted: Bool        { audioRouter.isMuted }

    // MARK: - Apply

    /// Single entry point: writes graphics to sink.
    /// Audio application is handled by GameModel's mirror chain (init + didSet on @Published properties).
    /// Called from GameModel.init (sink=nil) and MetalRenderer.setGameModel (sink=self).
    /// No lock is held while calling sink (sink is @MainActor, called from @MainActor apply).
    @MainActor
    public func apply(on sink: GraphicsSettingsSink?) {
        if let sink {
            let (vsync, fps) = lock.withLock { (_vsyncEnabled, _fpsCap) }
            sink.setVsync(vsync)
            sink.setFPSCap(fps)
        }
    }
}

// MARK: - InMemorySettingsStorage (tests and headless runs — single conformance)

/// In-memory `SettingsStorage` for tests and headless runs. Never touches real UserDefaults.
final class InMemorySettingsStorage: SettingsStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Any] = [:]

    func bool(forKey key: String) -> Bool       { lock.withLock { values[key] as? Bool ?? false } }
    func integer(forKey key: String) -> Int     { lock.withLock { values[key] as? Int ?? 0 } }
    func float(forKey key: String) -> Float     { lock.withLock { values[key] as? Float ?? 0 } }
    func string(forKey key: String) -> String?  { lock.withLock { values[key] as? String } }
    func data(forKey key: String) -> Data?      { lock.withLock { values[key] as? Data } }
    func array(forKey key: String) -> [Any]?    { lock.withLock { values[key] as? [Any] } }
    func dictionary(forKey key: String) -> [String: Any]? { lock.withLock { values[key] as? [String: Any] } }

    func set(_ value: Bool, forKey key: String)       { lock.withLock { values[key] = value } }
    func set(_ value: Int, forKey key: String)        { lock.withLock { values[key] = value } }
    func set(_ value: Float, forKey key: String)      { lock.withLock { values[key] = value } }
    func set(_ value: String?, forKey key: String)    { lock.withLock { values[key] = value } }
    func set(_ value: Data?, forKey key: String)      { lock.withLock { values[key] = value } }
    func set(_ value: [Any]?, forKey key: String)     { lock.withLock { values[key] = value } }
    func set(_ value: [String: Any]?, forKey key: String) { lock.withLock { values[key] = value } }

    /// Must not overwrite already-set values (mirrors InMemoryAudioSettingsStorage's nil-check).
    /// A second store over a pre-populated fake must not silently reset to defaults.
    func registerDefaults(_ defaults: [String: Any]) {
        lock.withLock {
            for (key, value) in defaults where values[key] == nil {
                values[key] = value
            }
        }
    }
}

// MARK: - SharedInMemorySettingsStorage (tests — dual conforms SettingsStorage + AudioRouter.AudioSettingsStorage)

/// In-memory storage that satisfies both `SettingsStorage` and `AudioRouter.AudioSettingsStorage`
/// for testing audio delegation and namespace non-collision.
final class SharedInMemorySettingsStorage: SettingsStorage, AudioRouter.AudioSettingsStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Any] = [:]

    func bool(forKey key: String) -> Bool       { lock.withLock { values[key] as? Bool ?? false } }
    func integer(forKey key: String) -> Int     { lock.withLock { values[key] as? Int ?? 0 } }
    func float(forKey key: String) -> Float     { lock.withLock { values[key] as? Float ?? 0 } }
    func string(forKey key: String) -> String?  { lock.withLock { values[key] as? String } }
    func data(forKey key: String) -> Data?      { lock.withLock { values[key] as? Data } }
    func array(forKey key: String) -> [Any]?    { lock.withLock { values[key] as? [Any] } }
    func dictionary(forKey key: String) -> [String: Any]? { lock.withLock { values[key] as? [String: Any] } }

    func set(_ value: Bool, forKey key: String)       { lock.withLock { values[key] = value } }
    func set(_ value: Int, forKey key: String)        { lock.withLock { values[key] = value } }
    func set(_ value: Float, forKey key: String)      { lock.withLock { values[key] = value } }
    func set(_ value: String?, forKey key: String)    { lock.withLock { values[key] = value } }
    func set(_ value: Data?, forKey key: String)      { lock.withLock { values[key] = value } }
    func set(_ value: [Any]?, forKey key: String)     { lock.withLock { values[key] = value } }
    func set(_ value: [String: Any]?, forKey key: String) { lock.withLock { values[key] = value } }

    /// Must not overwrite already-set values (mirrors InMemoryAudioSettingsStorage's nil-check).
    func registerDefaults(_ defaults: [String: Any]) {
        lock.withLock {
            for (key, value) in defaults where values[key] == nil {
                values[key] = value
            }
        }
    }

    // AudioRouter.AudioSettingsStorage
    func registerFloatDefaults(_ defaults: [String: Float]) {
        lock.withLock {
            for (key, value) in defaults where values[key] == nil {
                values[key] = value
            }
        }
    }

    func registerBoolDefaults(_ defaults: [String: Bool]) {
        lock.withLock {
            for (key, value) in defaults where values[key] == nil {
                values[key] = value
            }
        }
    }
}

// MARK: - UserDefaultsSettingsStorage (production)

/// `UserDefaults`-backed `SettingsStorage` for production.
final class UserDefaultsSettingsStorage: SettingsStorage, @unchecked Sendable {
    private let defaults: UserDefaults
    init(_ defaults: UserDefaults = .standard) { self.defaults = defaults }
    func bool(forKey key: String) -> Bool       { defaults.bool(forKey: key) }
    func integer(forKey key: String) -> Int     { defaults.integer(forKey: key) }
    func float(forKey key: String) -> Float     { defaults.float(forKey: key) }
    func string(forKey key: String) -> String?  { defaults.string(forKey: key) }
    func data(forKey key: String) -> Data?      { defaults.data(forKey: key) }
    func array(forKey key: String) -> [Any]?    { defaults.array(forKey: key) }
    func dictionary(forKey key: String) -> [String: Any]? { defaults.dictionary(forKey: key) }
    func set(_ value: Bool, forKey key: String)       { defaults.set(value, forKey: key) }
    func set(_ value: Int, forKey key: String)        { defaults.set(value, forKey: key) }
    func set(_ value: Float, forKey key: String)      { defaults.set(value, forKey: key) }
    func set(_ value: String?, forKey key: String)    { defaults.set(value, forKey: key) }
    func set(_ value: Data?, forKey key: String)      { defaults.set(value, forKey: key) }
    func set(_ value: [Any]?, forKey key: String)     { defaults.set(value, forKey: key) }
    func set(_ value: [String: Any]?, forKey key: String) { defaults.set(value, forKey: key) }
    func registerDefaults(_ defaults: [String: Any]) { self.defaults.register(defaults: defaults) }
}
