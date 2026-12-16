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
    public static let maximumStreamedDataFileBytes: UInt64 = 278_698_110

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
    /// `defaultDirectory` when none is given.
    public init(directory: URL? = nil, fileManager: FileManager = .default) {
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
        try validateSlot(slot)

        let dataURL = slotDataURL(slot)

        guard fileManager.fileExists(atPath: dataURL.path) else {
            return .empty
        }

        // Size from a stat so an over-cap file is rejected without being read:
        // past the streamed cap without being opened, and between the two caps
        // (where only a streamed save fits) after reading its magic alone.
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