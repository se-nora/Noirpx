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
///   slot_N.nrsv        — raw save bytes (from SaveCodec)
///   slot_N.meta.json   — JSON-encoded SaveSlotMetadata sidecar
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

    public let savesDirectory: URL

    private let fileManager: FileManager
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    /// Creates a store backed by the given directory (used by tests to avoid
    /// touching the real Documents folder). Default init points at the app
    /// sandbox Documents/noirpx/saves.
    public init(directory: URL? = nil, fileManager: FileManager = .default) {
        if let directory {
            self.savesDirectory = directory
        } else {
            self.savesDirectory = fileManager.urls(
                for: .documentDirectory, in: .userDomainMask
            )[0].appendingPathComponent("noirpx/saves", isDirectory: true)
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

    // MARK: - Validation

    private func validateSlot(_ slot: Int) throws {
        guard (1...3).contains(slot) else {
            throw SaveStoreError.invalidSlot(slot)
        }
    }

    // MARK: - Public API

    /// Atomically saves `runBytes` and `metadata` for `slot` (1...3).
    /// Writes to a `.tmp` then atomically replaces the final file.
    public func save(slot: Int, runBytes: [UInt8], metadata: SaveSlotMetadata) throws {
        try validateSlot(slot)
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
            let tmpMeta = savesDirectory.appendingPathComponent("slot_\(slot).meta.json.tmp")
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
        (1...Self.slotCount).map { slot in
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
    }

    /// Deletes both `slot_N.nrsv` and `slot_N.meta.json` for `slot`.
    /// Ignores missing files.
    public func delete(slot: Int) throws {
        try validateSlot(slot)
        let dataURL = slotDataURL(slot)
        let metaURL = slotMetaURL(slot)
        try? fileManager.removeItem(at: dataURL)
        try? fileManager.removeItem(at: metaURL)
    }

    // MARK: - Shared slot validation

    /// Checks one slot's header bytes, size, and sidecar, in the order and with
    /// the error values `load(slot:)` has always used. `header` is the first
    /// up-to-24 bytes of the `.nrsv` file with indices starting at 0;
    /// `fileSize` is the whole file's size. No step traps on any input.
    func validate(slot: Int, header: Data, fileSize: UInt64) -> Result<SaveSlotMetadata, SaveStoreError> {
        // Validate magic NRSV (first 4 bytes).
        guard header.count >= 4, header[0] == 0x4E, header[1] == 0x52, header[2] == 0x53, header[3] == 0x56 else {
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

        // Cross-check format version: header bytes 4-5 vs sidecar formatVersion.
        guard header.count >= 6 else {
            return .failure(.corruptedSave)
        }
        let headerVersion = UInt16(header[4]) | (UInt16(header[5]) << 8)
        guard headerVersion == metadata.formatVersion else {
            return .failure(.corruptedSave)
        }

        // Cross-check declared payload length (header bytes 12-15) vs actual file size.
        // NRSV format: 24-byte header + payload; declared length excludes header.
        guard header.count >= Self.headerSize else {
            return .failure(.corruptedSave)
        }
        let declaredPayloadLength = UInt32(header[12]) | (UInt32(header[13]) << 8) | (UInt32(header[14]) << 16) | (UInt32(header[15]) << 24)
        guard fileSize >= UInt64(Self.headerSize),
              fileSize - UInt64(Self.headerSize) == UInt64(declaredPayloadLength) else {
            return .failure(.corruptedSave)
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

    private func ensureDirectoryExists() throws {
        if !fileManager.fileExists(atPath: savesDirectory.path) {
            try fileManager.createDirectory(
                at: savesDirectory,
                withIntermediateDirectories: true,
                attributes: nil
            )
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