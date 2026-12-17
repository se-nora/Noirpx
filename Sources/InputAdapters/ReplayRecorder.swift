import Foundation

/// The run a recording belongs to. Written once, as the header line.
public struct ReplayRunInfo: Sendable, Equatable {
    public let seed: UInt64
    public let width: Int
    public let height: Int
    public let level: Int
    public let biome: String
    /// The tick the run is at when recording starts; the first recorded tick is
    /// `startTick + 1`.
    public let startTick: UInt64
    public let modifiers: UInt16?

    public init(
        seed: UInt64, width: Int, height: Int, level: Int, biome: String,
        startTick: UInt64 = 0, modifiers: UInt16? = nil
    ) {
        self.seed = seed
        self.width = width
        self.height = height
        self.level = level
        self.biome = biome
        self.startTick = startTick
        self.modifiers = modifiers
    }
}

/// Where a recording's lines go. Each `write` is one whole line.
public protocol ReplaySink: AnyObject, Sendable {
    func write(_ data: Data) throws
    func close() throws
}

/// A sink over a file created exclusively, written unbuffered.
public final class FileReplaySink: ReplaySink, @unchecked Sendable {
    private let path: String
    private let handle: FileHandle
    private let lock = NSLock()
    private var isClosed = false

    /// Creates the missing parent folders, then the file. An existing file or
    /// any other failure throws `ReplayRecorderError.cannotOpen`.
    public init(creatingFileAt url: URL) throws {
        let path = url.path
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true
            )
        } catch {
            throw ReplayRecorderError.cannotOpen(path: path, reason: error.localizedDescription)
        }
        let descriptor = open(path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o644)
        guard descriptor >= 0 else {
            throw ReplayRecorderError.cannotOpen(path: path, reason: String(cString: strerror(errno)))
        }
        self.path = path
        handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }

    public func write(_ data: Data) throws {
        lock.lock()
        defer { lock.unlock() }
        guard !isClosed else {
            throw ReplayRecorderError.writeFailed(path: path, reason: "the file is closed")
        }
        do {
            try handle.write(contentsOf: data)
        } catch {
            throw ReplayRecorderError.writeFailed(path: path, reason: error.localizedDescription)
        }
    }

    /// Closes the file; a second call does nothing.
    public func close() throws {
        lock.lock()
        defer { lock.unlock() }
        guard !isClosed else { return }
        isClosed = true
        do {
            try handle.close()
        } catch {
            throw ReplayRecorderError.writeFailed(path: path, reason: error.localizedDescription)
        }
    }
}

public enum ReplayRecorderError: Error, Equatable, Sendable {
    /// `directoryEnvironmentKey` holds this value, which is not an absolute path.
    case invalidDirectoryOverride(String)
    case alreadyRecording
    case notRecording
    case cannotOpen(path: String, reason: String)
    case unexpectedTick(received: UInt64, expected: UInt64)
    /// A write, a close or an encoding failed.
    case writeFailed(path: String, reason: String)
}

/// Records the snapshots a run consumes as JSON Lines: one header line, then
/// one line per tick, as a `JSONEncoder` with sorted keys writes them.
///
/// Lines are written directly, one `write` per line, so a crash loses at most
/// the line in flight. The first failure latches: nothing more is written and
/// `stopRecording()` throws it. `record` is a cheap early return while idle.
public final class ReplayRecorder: @unchecked Sendable {
    /// The launch argument that turns recording on.
    public static let launchArgument = "--record-replay"

    /// Environment variable naming another folder for the recordings. Must be
    /// an absolute path.
    public static let directoryEnvironmentKey = "NOIRPX_REPLAY_DIR"

    private static let formatVersion = 1

    private struct Header: Encodable {
        struct Size: Encodable {
            let width: Int
            let height: Int
        }

        let version: Int
        let timestamp: String
        let seed: UInt64
        let size: Size
        let level: Int
        let biome: String
        let startTick: UInt64
        let modifiers: UInt16?
    }

    private struct TickLine: Encodable {
        let tick: UInt64
        let input: InputSnapshot
    }

    private struct Session {
        let sink: any ReplaySink
        let url: URL
        var expectedTick: UInt64
        var failure: ReplayRecorderError?
    }

    private let directory: URL
    private let sessionId: String
    private let now: @Sendable () -> Date
    private let openSink: @Sendable (URL) throws -> any ReplaySink
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()
    private let lock = NSLock()
    private var session: Session?
    private var nextSequence = 1

    /// The recordings folder: in the override folder if one is set, else in
    /// Application Support. An empty or relative override throws, so a
    /// mistyped one never falls back to the default.
    public static func defaultDirectory(
        environment: [String: String], fileManager: FileManager
    ) throws -> URL {
        if let override = environment[directoryEnvironmentKey] {
            guard override.hasPrefix("/") else {
                throw ReplayRecorderError.invalidDirectoryOverride(override)
            }
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Noirpx", isDirectory: true)
            .appendingPathComponent("replays", isDirectory: true)
    }

    /// `defaultDirectory` when `arguments` hold `launchArgument`, else nil
    /// without reading the environment.
    public static func launchDirectory(
        arguments: [String], environment: [String: String], fileManager: FileManager
    ) throws -> URL? {
        guard arguments.contains(launchArgument) else { return nil }
        return try defaultDirectory(environment: environment, fileManager: fileManager)
    }

    public init(
        directory: URL,
        sessionId: String = UUID().uuidString,
        now: @escaping @Sendable () -> Date = { Date() },
        openSink: @escaping @Sendable (URL) throws -> any ReplaySink = { try FileReplaySink(creatingFileAt: $0) }
    ) {
        self.directory = directory
        self.sessionId = sessionId
        self.now = now
        self.openSink = openSink
    }

    public var isRecording: Bool {
        lock.lock()
        defer { lock.unlock() }
        return session != nil
    }

    /// Opens `<sessionId>-<sequence>.jsonl` and writes the header line. The
    /// sequence advances once a file is open. Returns the file's URL.
    @discardableResult
    public func startRecording(runInfo: ReplayRunInfo) throws -> URL {
        lock.lock()
        defer { lock.unlock() }
        guard session == nil else { throw ReplayRecorderError.alreadyRecording }

        let sequence = String(format: "%06d", nextSequence)
        let url = directory.appendingPathComponent("\(sessionId)-\(sequence).jsonl")
        let sink: any ReplaySink
        do {
            sink = try openSink(url)
        } catch let error as ReplayRecorderError {
            throw error
        } catch {
            throw ReplayRecorderError.cannotOpen(path: url.path, reason: String(describing: error))
        }
        nextSequence += 1

        let header = Header(
            version: Self.formatVersion,
            timestamp: ISO8601DateFormatter().string(from: now()),
            seed: runInfo.seed,
            size: Header.Size(width: runInfo.width, height: runInfo.height),
            level: runInfo.level,
            biome: runInfo.biome,
            startTick: runInfo.startTick,
            modifiers: runInfo.modifiers
        )
        do {
            try sink.write(line(encoding: header))
        } catch {
            try? sink.close()
            throw Self.writeFailure(error, path: url.path)
        }
        session = Session(sink: sink, url: url, expectedTick: runInfo.startTick &+ 1)
        return url
    }

    /// Writes the line for `snapshot`, consumed at `tick`, which must follow
    /// the previous tick. Returns false, writing nothing, when no recording is
    /// open, after an earlier failure, or when this one fails; a failure is
    /// reported by `stopRecording()`.
    @discardableResult
    public func record(snapshot: InputSnapshot, tick: UInt64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard var current = session, current.failure == nil else { return false }

        guard tick == current.expectedTick else {
            current.failure = .unexpectedTick(received: tick, expected: current.expectedTick)
            session = current
            return false
        }
        do {
            try current.sink.write(line(encoding: TickLine(tick: tick, input: snapshot)))
        } catch {
            current.failure = Self.writeFailure(error, path: current.url.path)
            session = current
            return false
        }
        current.expectedTick = tick &+ 1
        session = current
        return true
    }

    /// Closes the file and returns its URL, ready for a new `startRecording`.
    /// Throws the failure `record` latched, or a close failure, after closing.
    @discardableResult
    public func stopRecording() throws -> URL {
        lock.lock()
        defer { lock.unlock() }
        guard let current = session else { throw ReplayRecorderError.notRecording }
        session = nil

        var closeFailure: ReplayRecorderError?
        do {
            try current.sink.close()
        } catch {
            closeFailure = Self.writeFailure(error, path: current.url.path)
        }
        if let failure = current.failure ?? closeFailure {
            throw failure
        }
        return current.url
    }

    private func line(encoding value: some Encodable) throws -> Data {
        var data = try encoder.encode(value)
        data.append(0x0A)
        return data
    }

    private static func writeFailure(_ error: any Error, path: String) -> ReplayRecorderError {
        if let recorderError = error as? ReplayRecorderError, case .writeFailed = recorderError {
            return recorderError
        }
        return .writeFailed(path: path, reason: String(describing: error))
    }
}
