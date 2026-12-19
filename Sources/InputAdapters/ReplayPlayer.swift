import Foundation

/// The header line of a version-1 recording: the run the file belongs to.
public struct ReplayHeader: Sendable, Equatable {
    /// The format version; always 1 for a header the player accepts.
    public let version: Int
    /// When the recording started, to whole seconds.
    public let timestamp: Date
    /// The run the file describes, as `ReplayRecorder` was given it.
    public let runInfo: ReplayRunInfo

    public var seed: UInt64 { runInfo.seed }
    public var width: Int { runInfo.width }
    public var height: Int { runInfo.height }
    public var level: Int { runInfo.level }
    public var biome: String { runInfo.biome }
    /// The tick the run was at when recording started; the first recorded tick
    /// is `startTick + 1`.
    public var startTick: UInt64 { runInfo.startTick }
    public var modifiers: UInt16? { runInfo.modifiers }

    public init(version: Int, timestamp: Date, runInfo: ReplayRunInfo) {
        self.version = version
        self.timestamp = timestamp
        self.runInfo = runInfo
    }
}

public enum ReplayError: Error, Equatable, Sendable {
    /// No file exists at `path`.
    case notFound(path: String)
    /// The file exists but reading it failed (a folder, no permission).
    case cannotRead(path: String, reason: String)
    /// A line that is not valid, or a tick out of order. `line` is 1-based and
    /// the header is line 1.
    case corrupted(path: String, line: Int, reason: String)
    /// The header names a format version the player does not read.
    case unsupportedVersion(path: String, version: Int)
    /// `startPlayback` was called while a file is open.
    case alreadyPlaying
    /// `nextSnapshot` was called with no file open.
    case notPlaying
}

/// Reads a version-1 recording made by `ReplayRecorder`: its header, then the
/// `InputSnapshot` of each tick in file order.
///
/// The whole file is read into memory on `startPlayback`, and lines are decoded
/// one at a time as `nextSnapshot` asks for them, so an error is reported at
/// its line. The first error ends playback, because a replay that skips a tick
/// diverges without a trace. A last line without its final `\n` is a truncated
/// write and is ignored, as is the end of the file: both end playback with nil.
///
/// The player reads only the file it is given: no clock, no randomness. Calls
/// are serialized by a lock.
public final class ReplayPlayer: @unchecked Sendable {
    private static let formatVersion = 1

    private struct VersionProbe: Decodable {
        let version: Int
    }

    private struct HeaderLine: Decodable {
        struct Size: Decodable {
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

    private struct TickLine: Decodable {
        let tick: UInt64
        let input: InputSnapshot
    }

    private struct Session {
        let path: String
        let header: ReplayHeader
        let data: Data
        var cursor: Data.Index
        var lineNumber: Int
        var expectedTick: UInt64
    }

    private let lock = NSLock()
    private let decoder = JSONDecoder()
    private var session: Session?

    public init() {}

    /// True from a successful `startPlayback` until the end of the file, an
    /// error or `stopPlayback()`.
    public var isPlaying: Bool {
        lock.lock()
        defer { lock.unlock() }
        return session != nil
    }

    /// The header of the open file; nil whenever the player is not playing.
    public var header: ReplayHeader? {
        lock.lock()
        defer { lock.unlock() }
        return session?.header
    }

    /// Reads the file at `url` and its header line, and returns the header.
    /// Throws `ReplayError.alreadyPlaying` while a file is open; any other
    /// failure leaves the player stopped.
    @discardableResult
    public func startPlayback(url: URL) throws -> ReplayHeader {
        lock.lock()
        defer { lock.unlock() }
        guard session == nil else { throw ReplayError.alreadyPlaying }

        let path = url.path
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw Self.readFailure(error, path: path)
        }

        var cursor = data.startIndex
        guard let line = Self.nextLine(in: data, cursor: &cursor) else {
            throw ReplayError.corrupted(path: path, line: 1, reason: "no complete header line")
        }
        let probe: VersionProbe
        do {
            probe = try decoder.decode(VersionProbe.self, from: line)
        } catch {
            throw ReplayError.corrupted(path: path, line: 1, reason: String(describing: error))
        }
        guard probe.version == Self.formatVersion else {
            throw ReplayError.unsupportedVersion(path: path, version: probe.version)
        }
        let headerLine: HeaderLine
        do {
            headerLine = try decoder.decode(HeaderLine.self, from: line)
        } catch {
            throw ReplayError.corrupted(path: path, line: 1, reason: String(describing: error))
        }
        guard let timestamp = ISO8601DateFormatter().date(from: headerLine.timestamp) else {
            throw ReplayError.corrupted(
                path: path, line: 1, reason: "timestamp \"\(headerLine.timestamp)\" is not ISO-8601"
            )
        }

        let header = ReplayHeader(
            version: headerLine.version,
            timestamp: timestamp,
            runInfo: ReplayRunInfo(
                seed: headerLine.seed,
                width: headerLine.size.width,
                height: headerLine.size.height,
                level: headerLine.level,
                biome: headerLine.biome,
                startTick: headerLine.startTick,
                modifiers: headerLine.modifiers
            )
        )
        session = Session(
            path: path, header: header, data: data, cursor: cursor,
            lineNumber: 1, expectedTick: headerLine.startTick &+ 1
        )
        return header
    }

    /// The next tick's snapshot, as written (not clamped), or nil at the end
    /// of the file, which ends playback. Throws `ReplayError.notPlaying` with
    /// no file open, and `ReplayError.corrupted` for a line that does not
    /// decode or whose tick is not the previous one plus one; that error also
    /// ends playback.
    public func nextSnapshot() throws -> InputSnapshot? {
        lock.lock()
        defer { lock.unlock() }
        guard var current = session else { throw ReplayError.notPlaying }

        guard let line = Self.nextLine(in: current.data, cursor: &current.cursor) else {
            session = nil
            return nil
        }
        current.lineNumber += 1
        do {
            let tickLine = try decoder.decode(TickLine.self, from: line)
            guard tickLine.tick == current.expectedTick else {
                throw ReplayError.corrupted(
                    path: current.path, line: current.lineNumber,
                    reason: "tick \(tickLine.tick), expected \(current.expectedTick)"
                )
            }
            current.expectedTick = tickLine.tick &+ 1
            session = current
            return tickLine.input
        } catch let error as ReplayError {
            session = nil
            throw error
        } catch {
            session = nil
            throw ReplayError.corrupted(
                path: current.path, line: current.lineNumber, reason: String(describing: error)
            )
        }
    }

    /// Closes the file and drops what was read. Does nothing when stopped.
    public func stopPlayback() {
        lock.lock()
        defer { lock.unlock() }
        session = nil
    }

    /// The line from `cursor` up to the next `\n`, moving `cursor` past it. Nil
    /// when no `\n` is left, so a truncated last line is never returned.
    private static func nextLine(in data: Data, cursor: inout Data.Index) -> Data? {
        guard let newline = data[cursor...].firstIndex(of: 0x0A) else { return nil }
        let line = data[cursor..<newline]
        cursor = newline + 1
        return line
    }

    private static func readFailure(_ error: any Error, path: String) -> ReplayError {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain, nsError.code == CocoaError.fileReadNoSuchFile.rawValue {
            return .notFound(path: path)
        }
        if nsError.domain == NSPOSIXErrorDomain, nsError.code == Int(ENOENT) {
            return .notFound(path: path)
        }
        return .cannotRead(path: path, reason: error.localizedDescription)
    }
}
