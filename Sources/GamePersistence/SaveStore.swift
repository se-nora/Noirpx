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
/// only a `.tmp`, which is never visible to load() or listSlots().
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
        let metaURL = slotMetaURL(slot)

        guard fileManager.fileExists(atPath: dataURL.path) else {
            return .empty
        }

        let data: Data
        do {
            data = try Data(contentsOf: dataURL)
        } catch {
            return .corrupted(.readFailed(error))
        }

        // Validate magic NRSV (first 4 bytes).
        guard data.count >= 4, data[0] == 0x4E, data[1] == 0x52, data[2] == 0x53, data[3] == 0x56 else {
            return .corrupted(.corruptedSave)
        }

        // Read sidecar metadata before cross-checking header fields.
        guard fileManager.fileExists(atPath: metaURL.path) else {
            return .corrupted(.missingFile(metaURL.path))
        }
        let metadata: SaveSlotMetadata
        do {
            metadata = try decoder.decode(SaveSlotMetadata.self, from: try Data(contentsOf: metaURL))
        } catch {
            return .corrupted(.jsonDecodeFailed(error))
        }

        // Cross-check format version: header bytes 4-5 vs sidecar formatVersion.
        guard data.count >= 6 else {
            return .corrupted(.corruptedSave)
        }
        let headerVersion = UInt16(data[4]) | (UInt16(data[5]) << 8)
        guard headerVersion == metadata.formatVersion else {
            return .corrupted(.corruptedSave)
        }

        // Cross-check declared payload length (header bytes 12-15) vs actual data.
        // NRSV format: 24-byte header + payload; declared length excludes header.
        guard data.count >= 24 else {
            return .corrupted(.corruptedSave)
        }
        let declaredPayloadLength = UInt32(data[12]) | (UInt32(data[13]) << 8) | (UInt32(data[14]) << 16) | (UInt32(data[15]) << 24)
        guard UInt32(data.count - 24) == declaredPayloadLength else {
            return .corrupted(.corruptedSave)
        }

        // Cross-consistency: metadata sidecar must describe this slot and payload size.
        guard metadata.slotIndex == slot else {
            return .corrupted(.corruptedSave)
        }
        guard metadata.fileSize == data.count else {
            return .corrupted(.corruptedSave)
        }

        return .success(data, metadata)
    }

    /// Returns metadata for all 3 slots. Missing sidecar → slot omitted.
    /// Sidecar present but .nrsv missing/corrupt → metadata with formatVersion = 0.
    public func listSlots() -> [SaveSlotMetadata] {
        var result: [SaveSlotMetadata] = []
        for slot in 1...3 {
            let dataURL = slotDataURL(slot)
            let metaURL = slotMetaURL(slot)

            guard fileManager.fileExists(atPath: dataURL.path) else {
                continue
            }
            guard fileManager.fileExists(atPath: metaURL.path) else {
                continue
            }
            do {
                let metadata = try decoder.decode(SaveSlotMetadata.self, from: Data(contentsOf: metaURL))
                result.append(metadata)
            } catch {
                // Corrupt sidecar → slot omitted
                continue
            }
        }
        return result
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