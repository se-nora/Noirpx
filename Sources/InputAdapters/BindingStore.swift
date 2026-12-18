import Foundation

/// The physical inputs bound to each action, in one section per kind of device.
/// The strings are identifiers that only the adapter reading them interprets.
/// An action absent from a section is unbound.
public struct BindingStore: Sendable, Equatable, Codable {
    public enum Platform: String, CaseIterable, Sendable, Hashable {
        case macOS
        case iOS
        case gamepad
    }

    public var keyboard: [InputAction: [String]]
    public var gamepad: [InputAction: [String]]
    public var touch: [InputAction: [String]]

    public init(
        keyboard: [InputAction: [String]] = [:],
        gamepad: [InputAction: [String]] = [:],
        touch: [InputAction: [String]] = [:]
    ) {
        self.keyboard = keyboard
        self.gamepad = gamepad
        self.touch = touch
    }

    private enum CodingKeys: String, CodingKey {
        case keyboard
        case gamepad
        case touch
    }

    private struct AnyKey: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }

        init(stringValue: String) {
            self.stringValue = stringValue
        }

        init?(intValue _: Int) {
            nil
        }
    }

    /// Fails on a missing section or an unknown top-level key, so a file this
    /// version cannot fully read is never saved over with part of it lost.
    public init(from decoder: any Decoder) throws {
        let everything = try decoder.container(keyedBy: AnyKey.self)
        if let unknown = everything.allKeys.first(where: { CodingKeys(stringValue: $0.stringValue) == nil }) {
            throw DecodingError.dataCorruptedError(
                forKey: unknown, in: everything,
                debugDescription: "Unknown binding section \"\(unknown.stringValue)\""
            )
        }
        let sections = try decoder.container(keyedBy: CodingKeys.self)
        keyboard = try sections.decode([InputAction: [String]].self, forKey: .keyboard)
        gamepad = try sections.decode([InputAction: [String]].self, forKey: .gamepad)
        touch = try sections.decode([InputAction: [String]].self, forKey: .touch)
    }

    /// Keyboard entries follow the macOS host's keys. Gamepad entries are
    /// placeholder names the stub GamepadAdapter does not read. Touch entries
    /// are read by TouchAdapter.
    public static let defaults = BindingStore(
        keyboard: [
            .moveLeft: ["key:0", "key:123"],
            .moveRight: ["key:2", "key:124"],
            .jump: ["key:49", "key:13", "key:126"],
            .paint: ["mouse:left"],
            .cast: ["mouse:right"],
            .collectFluid: ["key:9"],
            .pourFluid: ["key:11"],
            .throwFlask: ["key:17"],
            .wandNext: ["key:30"],
            .wandPrevious: ["key:33"],
            .brushRadiusUp: ["key:24"],
            .brushRadiusDown: ["key:27"],
            .restart: ["key:15"],
            .newRun: ["key:45"],
            .pause: ["key:53"],
            .toggleMap: ["key:46"],
            .toggleInventory: ["key:48"],
            .toggleCrafting: ["key:8"],
        ],
        gamepad: [
            .moveLeft: ["button:leftStickX<0"],
            .moveRight: ["button:leftStickX>0"],
            .jump: ["button:A"],
            .paint: ["button:X"],
            .cast: ["button:Y"],
            .pause: ["button:menu"],
            .moveHorizontal: ["axis:leftStickX"],
            .aimHorizontal: ["axis:rightStickX"],
            .aimVertical: ["axis:rightStickY"],
        ],
        touch: [
            .moveLeft: ["touch:leftThird"],
            .moveRight: ["touch:rightThird"],
            .jump: ["touch:centerBottom"],
            .paint: ["touch:drag"],
            .cast: ["touch:longPress"],
        ]
    )

    /// Environment variable naming another folder for the player's files. Must
    /// be an absolute path. Its twin is `SaveStore.directoryEnvironmentKey`.
    public static let directoryEnvironmentKey = "NOIRPX_SAVE_DIR"

    private static let fileName = "bindings.json"

    /// The inputs bound to `action` on `platform`, empty when it is unbound.
    public func keys(for action: InputAction, platform: Platform) -> [String] {
        let section = switch platform {
        case .macOS: keyboard
        case .iOS: touch
        case .gamepad: gamepad
        }
        return section[action] ?? []
    }

    /// The bindings file: in the override folder if one is set, else in
    /// Application Support. An empty or relative override throws, so a mistyped
    /// one never falls back to the player's file.
    public static func defaultURL(environment: [String: String], fileManager: FileManager) throws -> URL {
        if let override = environment[directoryEnvironmentKey] {
            guard override.hasPrefix("/") else {
                throw BindingStoreError.invalidDirectoryOverride(override)
            }
            return URL(fileURLWithPath: override, isDirectory: true)
                .appendingPathComponent(fileName)
        }
        return fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Noirpx", isDirectory: true)
            .appendingPathComponent(fileName)
    }

    /// The bindings saved at `url`, or `defaults` when there is no file. Any
    /// other failure to read or decode throws. Writes nothing.
    public static func load(from url: URL) throws -> BindingStore {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return .defaults
        }
        return try JSONDecoder().decode(BindingStore.self, from: data)
    }

    /// `load(from:)` at `defaultURL`.
    public static func load(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) throws -> BindingStore {
        try load(from: defaultURL(environment: environment, fileManager: fileManager))
    }

    /// Replaces the file at `url` atomically, creating its parent folders.
    public func save(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try data.write(to: url, options: .atomic)
    }
}

public enum BindingStoreError: Error, Equatable, Sendable {
    /// `directoryEnvironmentKey` holds this value, which is not an absolute path.
    case invalidDirectoryOverride(String)
}
