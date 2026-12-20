import Darwin
import Foundation

/// LoadResult returned by SaveStore.load.
public enum LoadResult: Sendable {
    case success(Data, SaveSlotMetadata)
    case corrupted(SaveStoreError)
    case empty
}

/// Atomic file-based save store for exactly 3 fixed save slots.
///
/// Each slot stores two files:
///   slot_N.nrsv        — raw save bytes: a Cave Run from SaveCodec (magic
///                        NRSV) or a streamed run from StreamedRunCodec (NRSW)
///   slot_N.meta.json   — JSON-encoded SaveSlotMetadata sidecar, whose
///                        `runKind` must name the kind the magic does
///
/// Writes use a temp file + atomic replace so a crash mid-write leaves
/// only a `.tmp`, which is never visible to load() or slotStatuses().
/// @unchecked Sendable because FileManager/JSONEncoder/JSONDecoder are thread-safe
/// Foundation types but don't formally conform to Sendable on all SDKs.
public struct SaveStore: @unchecked Sendable {
    private static let _testingLock = NSLock()
    nonisolated(unsafe) private static var _sharedForTesting: SaveStore?
    public static let shared = SaveStore()

    /// Test seam: injects a test SaveStore instance. Call with `nil` to reset to default.
    public static func setSharedForTesting(_ store: SaveStore?) {
        _testingLock.lock()
        defer { _testingLock.unlock() }
        _sharedForTesting = store
    }

    /// Returns the effective shared instance (test override or default).
    public static var effectiveShared: SaveStore {
        _testingLock.lock()
        defer { _testingLock.unlock() }
        return _sharedForTesting ?? shared
    }

    /// Number of fixed save slots (1...slotCount).
    public static let slotCount = 3

    /// Size in bytes of the NRSV header that precedes the payload.
    static let headerSize = 24

    static let caveMagic = Array("NRSV".utf8)
    /// `StreamedRunCodec.magic`, pinned by a SimulationCoreTests test.
    static let streamedMagic = Array("NRSW".utf8)

    /// Largest Cave Run `.nrsv` file the store accepts: the 24-byte header plus
    /// the codec's 16 MiB payload limit (`SaveCodec.maximumPayloadBytes`, pinned
    /// by a SimulationCoreTests test because this module cannot import it).
    public static let maximumDataFileBytes: UInt64 = 24 + 16 * 1024 * 1024

    /// Largest streamed-run data file the store accepts, and so the largest
    /// file of either kind: `StreamedRunCodec.maximumEncodedByteCount`, pinned
    /// by a SimulationCoreTests test. A file past this cap, or past the Cave
    /// cap without NRSW magic, is `.corrupted` from its size (and at most its
    /// first 4 bytes) and is never read in full.
    public static let maximumStreamedDataFileBytes: UInt64 = 278_710_596

    /// The data-file size cap of `kind`.
    static func maximumDataFileBytes(for kind: SaveSlotRunKind) -> UInt64 {
        switch kind {
        case .cave: return maximumDataFileBytes
        case .streamed: return maximumStreamedDataFileBytes
        }
    }

    /// The run kind the leading magic bytes name, or nil for any other bytes.
    static func runKind<Bytes: Collection>(magic bytes: Bytes) -> SaveSlotRunKind? where Bytes.Element == UInt8 {
        if bytes.starts(with: caveMagic) { return .cave }
        if bytes.starts(with: streamedMagic) { return .streamed }
        return nil
    }

    public let savesDirectory: URL

    private let fileManager: FileManager
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    /// Called with the slot right before a whole data file is read: by `load`
    /// on its calling thread, and by `SlotPayload.readBytes` on the reading one.
    private let dataReadObserver: SlotDataReadObserver?

    /// Environment variable naming another save folder, so tests and visual
    /// checks never touch the player's saves. Must be an absolute path.
    public static let directoryEnvironmentKey = "NOIRPX_SAVE_DIR"

    /// The folder used when no directory is passed to `init`: the override if
    /// set, else Application Support on macOS (Documents there is behind a
    /// privacy prompt, since the Mac app is not sandboxed) and the app
    /// container's Documents on iOS. Returns nil for an override that is empty
    /// or relative, so a mistyped one never falls back to the player's saves.
    static func defaultDirectory(
        environment: [String: String], fileManager: FileManager
    ) -> URL? {
        if let override = environment[directoryEnvironmentKey] {
            guard override.hasPrefix("/") else { return nil }
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        #if os(macOS)
        let base = FileManager.SearchPathDirectory.applicationSupportDirectory
        let path = "Noirpx/saves"
        #else
        let base = FileManager.SearchPathDirectory.documentDirectory
        let path = "noirpx/saves"
        #endif
        return fileManager.urls(for: base, in: .userDomainMask)[0]
            .appendingPathComponent(path, isDirectory: true)
    }

    /// Creates a store backed by the given directory, or by
    /// `defaultDirectory` when none is given. `dataReadObserver` sees every
    /// whole-file read of a slot's data file.
    public init(
        directory: URL? = nil,
        fileManager: FileManager = .default,
        dataReadObserver: SlotDataReadObserver? = nil
    ) {
        if let directory {
            self.savesDirectory = directory
        } else if let resolved = Self.defaultDirectory(
            environment: ProcessInfo.processInfo.environment, fileManager: fileManager
        ) {
            self.savesDirectory = resolved
        } else {
            fatalError("\(Self.directoryEnvironmentKey) must be an absolute path")
        }
        self.fileManager = fileManager
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
        self.dataReadObserver = dataReadObserver
    }

    // MARK: - Slot paths (internal for test access via @testable import)

    func slotDataURL(_ slot: Int) -> URL {
        savesDirectory.appendingPathComponent("slot_\(slot).nrsv")
    }

    func slotMetaURL(_ slot: Int) -> URL {
        savesDirectory.appendingPathComponent("slot_\(slot).meta.json")
    }

    func slotTmpURL(_ slot: Int) -> URL {
        savesDirectory.appendingPathComponent("slot_\(slot).nrsv.tmp")
    }

    func slotMetaTmpURL(_ slot: Int) -> URL {
        savesDirectory.appendingPathComponent("slot_\(slot).meta.json.tmp")
    }

    // MARK: - Validation

    private func validateSlot(_ slot: Int) throws {
        guard (1...3).contains(slot) else {
            throw SaveStoreError.invalidSlot(slot)
        }
    }

    // MARK: - Public API

    /// Atomically saves `runBytes` and `metadata` for `slot` (1...3).
    /// Writes to a `.tmp` then atomically replaces the final file.
    /// Before anything is written it refuses bytes whose magic is not that of
    /// `metadata.runKind` (`.corruptedSave`), that are longer than that kind's
    /// cap (`.oversizedData`), or whose count is not `metadata.fileSize`
    /// (`.corruptedSave`), so it never writes a file `load` refuses on size.
    public func save(slot: Int, runBytes: [UInt8], metadata: SaveSlotMetadata) throws {
        try validateSlot(slot)
        guard Self.runKind(magic: runBytes) == metadata.runKind else {
            throw SaveStoreError.corruptedSave
        }
        guard UInt64(runBytes.count) <= Self.maximumDataFileBytes(for: metadata.runKind) else {
            throw SaveStoreError.oversizedData(runBytes.count)
        }
        guard runBytes.count == metadata.fileSize else {
            throw SaveStoreError.corruptedSave
        }
        try ensureDirectoryExists()

        let dataURL = slotDataURL(slot)
        let metaURL = slotMetaURL(slot)

        // Write raw bytes via temp + atomic replace.
        let tmpData = slotTmpURL(slot)
        try Data(runBytes).write(to: tmpData, options: .atomic)
        try replaceItem(at: tmpData, to: dataURL)

        // Write metadata JSON via temp + atomic replace.
        do {
            let metaData = try encoder.encode(metadata)
            let tmpMeta = slotMetaTmpURL(slot)
            try metaData.write(to: tmpMeta, options: .atomic)
            try replaceItem(at: tmpMeta, to: metaURL)
        } catch {
            throw SaveStoreError.jsonEncodeFailed(error)
        }
    }

    /// Loads slot `slot`. Returns `.empty` when no `.nrsv` file exists,
    /// `.corrupted` when bytes or sidecar are invalid, or `.success` with
    /// byte-identical data and metadata. Never throws for corruption.
    public func load(slot: Int) throws -> LoadResult {
        let dataURL: URL
        switch try precheck(slot: slot) {
        case .present(let url):
            dataURL = url
        case .empty:
            return .empty
        case .corrupted(let error):
            return .corrupted(error)
        }

        dataReadObserver?(slot)
        let data: Data
        do {
            data = try Data(contentsOf: dataURL)
        } catch {
            return .corrupted(.readFailed(error))
        }

        switch validate(slot: slot, header: Data(data.prefix(Self.headerSize)), fileSize: UInt64(data.count)) {
        case .success(let metadata):
            return .success(data, metadata)
        case .failure(let error):
            return .corrupted(error)
        }
    }

    /// Opens slot `slot` for a later whole-file read through the returned
    /// payload, after the same checks and in the same order as `load(slot:)`:
    /// it throws only for an invalid slot, and is `.empty` or `.corrupted`
    /// exactly when `load` would be. Reads only the size, the first 24 bytes,
    /// and the sidecar. The open descriptor pins the file, so a save replacing
    /// the slot afterwards does not change what the payload reads.
    public func openPayload(slot: Int) throws -> SlotPayloadOpening {
        let dataURL: URL
        switch try precheck(slot: slot) {
        case .present(let url):
            dataURL = url
        case .empty:
            return .empty
        case .corrupted(let error):
            return .corrupted(error)
        }

        let descriptor = open(dataURL.path, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else {
            return .corrupted(.readFailed(currentPOSIXError()))
        }
        var status = stat()
        guard fstat(descriptor, &status) == 0 else {
            let error = currentPOSIXError()
            close(descriptor)
            return .corrupted(.readFailed(error))
        }
        let identity = SlotFileIdentity(status)

        let header: [UInt8]
        do {
            header = try readFully(descriptor, count: min(Self.headerSize, max(identity.size, 0)))
        } catch {
            close(descriptor)
            return .corrupted(.readFailed(error))
        }

        switch validate(slot: slot, header: Data(header), fileSize: UInt64(max(identity.size, 0))) {
        case .success(let metadata):
            return .opened(SlotPayload(
                slot: slot, metadata: metadata, identity: identity,
                fileDescriptor: descriptor, dataReadObserver: dataReadObserver
            ))
        case .failure(let error):
            close(descriptor)
            return .corrupted(error)
        }
    }

    /// The identity of slot `slot`'s data file right now, from a stat of its
    /// path; nil for an invalid slot, a missing file, or a failed stat.
    public func slotFileIdentity(slot: Int) -> SlotFileIdentity? {
        guard (1...Self.slotCount).contains(slot) else { return nil }
        var status = stat()
        guard stat(slotDataURL(slot).path, &status) == 0 else { return nil }
        return SlotFileIdentity(status)
    }

    /// Reports every slot (1...slotCount) as empty, occupied, or corrupted.
    /// Reads only the 24-byte header, the file size, and the sidecar of each
    /// slot, never the payload, and applies the same checks as `load(slot:)`.
    public func slotStatuses() -> [SaveSlotStatus] {
        (1...Self.slotCount).map(slotStatus)
    }

    /// One slot's status; the per-slot body of `slotStatuses()`.
    func slotStatus(_ slot: Int) -> SaveSlotStatus {
        let dataURL = slotDataURL(slot)
        guard fileManager.fileExists(atPath: dataURL.path) else {
            return .empty
        }
        let header: Data
        let fileSize: UInt64
        do {
            let handle = try FileHandle(forReadingFrom: dataURL)
            defer { try? handle.close() }
            header = try handle.read(upToCount: Self.headerSize) ?? Data()
            fileSize = try handle.seekToEnd()
        } catch {
            return .corrupted
        }
        switch validate(slot: slot, header: header, fileSize: fileSize) {
        case .success(let metadata):
            return .occupied(metadata)
        case .failure:
            return .corrupted
        }
    }

    /// Deletes `slot_N.nrsv`, `slot_N.meta.json`, and both leftover `.tmp`
    /// files for `slot`, in that order, stopping at the first failure. The data
    /// file goes first, so a partial result reads as `.empty`. Missing files
    /// are ignored; any other removal error is thrown as `.writeFailed`.
    public func delete(slot: Int) throws {
        try validateSlot(slot)
        try removeIfPresent(slotDataURL(slot))
        try removeIfPresent(slotMetaURL(slot))
        try removeIfPresent(slotTmpURL(slot))
        try removeIfPresent(slotMetaTmpURL(slot))
    }

    /// Deletes `slot` only if it is still `.corrupted` on disk right now.
    /// Returns `false`, touching nothing, when the slot is empty or occupied
    /// (it changed after the caller last looked); `true` after deleting.
    public func deleteCorrupted(slot: Int) throws -> Bool {
        try validateSlot(slot)
        guard case .corrupted = slotStatus(slot) else {
            return false
        }
        try delete(slot: slot)
        return true
    }

    // MARK: - Shared slot validation

    /// Checks one slot's header bytes, size, and sidecar, in the order and with
    /// the error values `load(slot:)` has always used for a Cave Run. `header`
    /// is the first up-to-24 bytes of the `.nrsv` file with indices starting
    /// at 0; `fileSize` is the whole file's size. The magic names the run
    /// kind, which sets the size cap and must match the sidecar's `runKind`.
    /// No step traps on any input.
    func validate(slot: Int, header: Data, fileSize: UInt64) -> Result<SaveSlotMetadata, SaveStoreError> {
        // Reject files past the largest cap from their size alone, before anything else is read.
        guard fileSize <= Self.maximumStreamedDataFileBytes else {
            return .failure(.corruptedSave)
        }

        // The magic (first 4 bytes) names the kind, whose cap applies next.
        guard let kind = Self.runKind(magic: header) else {
            return .failure(.corruptedSave)
        }
        guard fileSize <= Self.maximumDataFileBytes(for: kind) else {
            return .failure(.corruptedSave)
        }

        // Read sidecar metadata before cross-checking header fields.
        let metaURL = slotMetaURL(slot)
        guard fileManager.fileExists(atPath: metaURL.path) else {
            return .failure(.missingFile(metaURL.path))
        }
        let metadata: SaveSlotMetadata
        do {
            metadata = try decoder.decode(SaveSlotMetadata.self, from: try Data(contentsOf: metaURL))
        } catch {
            return .failure(.jsonDecodeFailed(error))
        }
        guard metadata.runKind == kind else {
            return .failure(.corruptedSave)
        }

        // Cross-check format version: header bytes 4-5 (in both formats) vs sidecar formatVersion.
        guard header.count >= 6 else {
            return .failure(.corruptedSave)
        }
        let headerVersion = UInt16(header[4]) | (UInt16(header[5]) << 8)
        guard headerVersion == metadata.formatVersion else {
            return .failure(.corruptedSave)
        }

        // Cross-check declared payload length (header bytes 12-15) vs actual file size.
        // NRSV format: 24-byte header + payload; declared length excludes header.
        // NRSW has no length field.
        if kind == .cave {
            guard header.count >= Self.headerSize else {
                return .failure(.corruptedSave)
            }
            let declaredPayloadLength = UInt32(header[12]) | (UInt32(header[13]) << 8) | (UInt32(header[14]) << 16) | (UInt32(header[15]) << 24)
            guard fileSize >= UInt64(Self.headerSize),
                  fileSize - UInt64(Self.headerSize) == UInt64(declaredPayloadLength) else {
                return .failure(.corruptedSave)
            }
        }

        // Cross-consistency: metadata sidecar must describe this slot and payload size.
        guard metadata.slotIndex == slot else {
            return .failure(.corruptedSave)
        }
        guard UInt64(exactly: metadata.fileSize) == fileSize else {
            return .failure(.corruptedSave)
        }

        return .success(metadata)
    }

    // MARK: - Private helpers

    /// What `precheck(slot:)` found before any whole-file read.
    private enum SlotPrecheck {
        /// The data file exists and passed the size caps.
        case present(URL)
        case empty
        case corrupted(SaveStoreError)
    }

    /// The checks `load(slot:)` and `openPayload(slot:)` share, in order: the
    /// slot number (throws), the file's existence, then its size from a stat so
    /// an over-cap file is rejected without being read: past the streamed cap
    /// without being opened, and between the two caps (where only a streamed
    /// save fits) after reading its magic alone.
    private func precheck(slot: Int) throws -> SlotPrecheck {
        try validateSlot(slot)

        let dataURL = slotDataURL(slot)

        guard fileManager.fileExists(atPath: dataURL.path) else {
            return .empty
        }

        let size: UInt64?
        do {
            let attributes = try fileManager.attributesOfItem(atPath: dataURL.path)
            size = (attributes[.size] as? NSNumber)?.uint64Value
        } catch {
            return .corrupted(.readFailed(error))
        }
        if let size {
            if size > Self.maximumStreamedDataFileBytes {
                return .corrupted(.corruptedSave)
            }
            if size > Self.maximumDataFileBytes, !startsWithStreamedMagic(dataURL) {
                return .corrupted(.corruptedSave)
            }
        }
        return .present(dataURL)
    }

    /// Whether the file at `url` starts with NRSW magic. Reads at most those
    /// 4 bytes; a file that cannot be opened or read counts as not streamed.
    private func startsWithStreamedMagic(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let magic = try? handle.read(upToCount: Self.streamedMagic.count) else { return false }
        return Self.runKind(magic: magic) == .streamed
    }

    private func ensureDirectoryExists() throws {
        if !fileManager.fileExists(atPath: savesDirectory.path) {
            try fileManager.createDirectory(
                at: savesDirectory,
                withIntermediateDirectories: true,
                attributes: nil
            )
        }
    }

    private func removeIfPresent(_ url: URL) throws {
        do {
            try fileManager.removeItem(at: url)
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return
        } catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT) {
            return
        } catch {
            throw SaveStoreError.writeFailed(error)
        }
    }

    private func replaceItem(at tempURL: URL, to finalURL: URL) throws {
        do {
            _ = try fileManager.replaceItemAt(finalURL, withItemAt: tempURL, backupItemName: nil, options: [])
        } catch {
            // Fallback to POSIX rename.
            try? fileManager.removeItem(at: finalURL)
            try fileManager.moveItem(at: tempURL, to: finalURL)
        }
    }
}

// MARK: - Slot payloads

/// Which file a slot's data path named when it was looked at: the stat fields
/// that change when the file is replaced (device, inode), rewritten (size,
/// modification time), or touched in any other way (status-change time).
public struct SlotFileIdentity: Equatable, Hashable, Sendable {
    public let device: UInt64
    public let inode: UInt64
    public let size: Int
    public let modifiedSeconds: Int64
    public let modifiedNanoseconds: Int64
    public let changedSeconds: Int64
    public let changedNanoseconds: Int64

    init(_ status: stat) {
        device = UInt64(truncatingIfNeeded: status.st_dev)
        inode = UInt64(truncatingIfNeeded: status.st_ino)
        size = Int(truncatingIfNeeded: status.st_size)
        modifiedSeconds = Int64(status.st_mtimespec.tv_sec)
        modifiedNanoseconds = Int64(status.st_mtimespec.tv_nsec)
        changedSeconds = Int64(status.st_ctimespec.tv_sec)
        changedNanoseconds = Int64(status.st_ctimespec.tv_nsec)
    }

    /// Whether `other` names the same file with the same bytes: equal in every
    /// field but the status-change time. A write, append or truncation moves
    /// the size or modification time; unlinking the file (as a save replacing
    /// the slot does) moves only the status-change time.
    func sameContentVersion(as other: SlotFileIdentity) -> Bool {
        device == other.device && inode == other.inode && size == other.size
            && modifiedSeconds == other.modifiedSeconds
            && modifiedNanoseconds == other.modifiedNanoseconds
    }

    /// 48 bytes, little-endian, in field order: device, inode, size and both
    /// seconds as 8 bytes each, both nanosecond counts (always below 10^9) as 4.
    public var markKey: Data {
        var key = Data(capacity: 48)
        func append<Value: FixedWidthInteger>(_ value: Value) {
            withUnsafeBytes(of: value.littleEndian) { key.append(contentsOf: $0) }
        }
        append(device)
        append(inode)
        append(Int64(size))
        append(modifiedSeconds)
        append(UInt32(truncatingIfNeeded: modifiedNanoseconds))
        append(changedSeconds)
        append(UInt32(truncatingIfNeeded: changedNanoseconds))
        return key
    }
}

/// Called with the slot number right before a slot's whole data file is read.
public typealias SlotDataReadObserver = @Sendable (_ slot: Int) -> Void

/// Why `SlotPayload.readBytes()` refused, wrapped in `SaveStoreError.readFailed`.
public enum SlotPayloadReadError: Error, Equatable, Sendable {
    /// The payload was already read once; its descriptor is closed.
    case alreadyRead
    /// The file ended early, or after the read its identity is not the same
    /// content version (`SlotFileIdentity.sameContentVersion(as:)`) as when
    /// it was opened.
    case changedDuringRead
}

/// What `SaveStore.openPayload(slot:)` found: the same three outcomes as
/// `LoadResult`, with an open payload in place of the bytes.
public enum SlotPayloadOpening: Sendable {
    case opened(SlotPayload)
    case empty
    case corrupted(SaveStoreError)
}

/// One slot's data file, opened and checked by `SaveStore.openPayload(slot:)`
/// and read in full once by `readBytes()`, on any thread. Holds the open
/// descriptor until that read or deinit, so the bytes read are those of the
/// file the checks saw even if a save replaced the slot meanwhile.
/// @unchecked Sendable because the descriptor is touched only under `lock`.
public final class SlotPayload: @unchecked Sendable, Equatable {
    public let slot: Int
    public let metadata: SaveSlotMetadata
    public let identity: SlotFileIdentity

    private let lock = NSLock()
    private var descriptor: Int32
    private let dataReadObserver: SlotDataReadObserver?

    init(
        slot: Int, metadata: SaveSlotMetadata, identity: SlotFileIdentity,
        fileDescriptor: Int32, dataReadObserver: SlotDataReadObserver?
    ) {
        self.slot = slot
        self.metadata = metadata
        self.identity = identity
        self.descriptor = fileDescriptor
        self.dataReadObserver = dataReadObserver
    }

    deinit {
        if descriptor >= 0 {
            close(descriptor)
        }
    }

    /// Whether the descriptor is still open (before `readBytes()`).
    var isOpen: Bool {
        lock.withLock { descriptor >= 0 }
    }

    /// The open descriptor, or -1 once closed.
    var fileDescriptor: Int32 {
        lock.withLock { descriptor }
    }

    /// Reads the whole file (`identity.size` bytes) and closes the descriptor.
    /// Throws `SaveStoreError.readFailed` wrapping `SlotPayloadReadError`
    /// (`.alreadyRead` on a second call, `.changedDuringRead` when the file
    /// ends early or its size or modification time changed) or the
    /// `POSIXError` of a failed read.
    public func readBytes() throws -> [UInt8] {
        try lock.withLock {
            guard descriptor >= 0 else {
                throw SaveStoreError.readFailed(SlotPayloadReadError.alreadyRead)
            }
            defer {
                close(descriptor)
                descriptor = -1
            }
            dataReadObserver?(slot)
            let bytes: [UInt8]
            var status = stat()
            do {
                bytes = try readFully(descriptor, count: identity.size)
                guard fstat(descriptor, &status) == 0 else {
                    throw currentPOSIXError()
                }
            } catch {
                throw SaveStoreError.readFailed(error)
            }
            guard SlotFileIdentity(status).sameContentVersion(as: identity) else {
                throw SaveStoreError.readFailed(SlotPayloadReadError.changedDuringRead)
            }
            return bytes
        }
    }

    public static func == (lhs: SlotPayload, rhs: SlotPayload) -> Bool {
        lhs === rhs
    }
}

/// `count` bytes from offset 0 of `descriptor`, retrying interrupted reads.
/// Throws `SlotPayloadReadError.changedDuringRead` when the file ends first,
/// and the `POSIXError` of a failed read.
private func readFully(_ descriptor: Int32, count: Int) throws -> [UInt8] {
    try [UInt8](unsafeUninitializedCapacity: count) { buffer, initializedCount in
        var offset = 0
        while offset < count {
            let result = pread(descriptor, buffer.baseAddress! + offset, count - offset, off_t(offset))
            if result < 0 {
                if errno == EINTR { continue }
                throw currentPOSIXError()
            }
            if result == 0 {
                throw SlotPayloadReadError.changedDuringRead
            }
            offset += result
        }
        initializedCount = count
    }
}

/// The calling thread's `errno` as a `POSIXError` (`EIO` if it names no code).
private func currentPOSIXError() -> POSIXError {
    POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
}