import XCTest
@testable import GamePersistence

final class SaveStoreTests: XCTestCase {

    private func makeStore() -> (SaveStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = SaveStore(directory: dir)
        return (store, dir)
    }

    private func cleanup(_ dir: URL) {
        // Only remove if it exists (testTmpFileIgnored may not create the directory)
        if FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.removeItem(at: dir)
        }
    }

    // Create valid NRSV data with 24-byte header + payload
    private func makeNRSVData(payload: [UInt8], formatVersion: UInt16 = 4) -> Data {
        var header = [UInt8](repeating: 0, count: 24)
        header[0] = 0x4E; header[1] = 0x52; header[2] = 0x53; header[3] = 0x56 // NRSV
        header[4] = UInt8(formatVersion & 0xFF)
        header[5] = UInt8((formatVersion >> 8) & 0xFF)
        // flags at 6-7 = 0
        // rulesVersion at 8-9 = 0
        // digestVersion at 10-11 = 0
        let payloadCount = UInt32(payload.count)
        header[12] = UInt8(payloadCount & 0xFF)
        header[13] = UInt8((payloadCount >> 8) & 0xFF)
        header[14] = UInt8((payloadCount >> 16) & 0xFF)
        header[15] = UInt8((payloadCount >> 24) & 0xFF)
        // digest at 16-23 = 0
        return Data(header + payload)
    }

    private func defaultDirectory(_ environment: [String: String]) -> URL? {
        SaveStore.defaultDirectory(environment: environment, fileManager: .default)
    }

    func testDefaultDirectoryUsesTheEnvironmentOverride() {
        XCTAssertEqual(defaultDirectory(["NOIRPX_SAVE_DIR": "/tmp/noirpx-override"])?.path,
                       "/tmp/noirpx-override")
    }

    func testDefaultDirectoryFailsClosedOnEmptyOrRelativeOverride() {
        XCTAssertNil(defaultDirectory(["NOIRPX_SAVE_DIR": ""]))
        XCTAssertNil(defaultDirectory(["NOIRPX_SAVE_DIR": "saves"]))
        XCTAssertNil(defaultDirectory(["NOIRPX_SAVE_DIR": "~/saves"]))
    }

    #if os(macOS)
    func testMacDefaultDirectoryIsApplicationSupportNotDocuments() throws {
        let path = try XCTUnwrap(defaultDirectory([:])).path
        XCTAssertTrue(path.hasSuffix("/Library/Application Support/Noirpx/saves"), path)
    }
    #endif

    func testAtomicWriteAndRead() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        let payload: [UInt8] = [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF]
        let bytes = makeNRSVData(payload: payload, formatVersion: 4)
        let metadata = SaveSlotMetadata(
            slotIndex: 2, seed: 12345, level: 3, biomeName: "caves",
            depthY: 10, runGold: 500, playTimeTicks: 42_000,
            saveDate: Date(), formatVersion: 4, fileSize: bytes.count
        )

        try store.save(slot: 2, runBytes: Array(bytes), metadata: metadata)

        // No .tmp should remain
        let tmp = dir.appendingPathComponent("slot_2.nrsv.tmp")
        XCTAssertFalse(FileManager.default.fileExists(atPath: tmp.path))

        // slotStatuses should show slot 2 occupied
        let statuses = store.slotStatuses()
        XCTAssertEqual(statuses.count, 3)
        XCTAssertEqual(statuses[0], .empty)
        XCTAssertEqual(statuses[1].metadata?.slotIndex, 2)
        XCTAssertEqual(statuses[2], .empty)

        // Fresh instance simulates process restart
        let store2 = SaveStore(directory: dir)
        let result = try store2.load(slot: 2)
        switch result {
        case .success(let loaded, let loadedMeta):
            XCTAssertEqual(Array(loaded), Array(bytes))
            // ISO8601 date encoding loses sub-second precision; compare with tolerance.
            XCTAssertEqual(loadedMeta.slotIndex, metadata.slotIndex)
            XCTAssertEqual(loadedMeta.seed, metadata.seed)
            XCTAssertEqual(loadedMeta.level, metadata.level)
            XCTAssertEqual(loadedMeta.biomeName, metadata.biomeName)
            XCTAssertEqual(loadedMeta.depthY, metadata.depthY)
            XCTAssertEqual(loadedMeta.runGold, metadata.runGold)
            XCTAssertEqual(loadedMeta.playTimeTicks, metadata.playTimeTicks)
            XCTAssertEqual(loadedMeta.formatVersion, metadata.formatVersion)
            XCTAssertEqual(loadedMeta.fileSize, metadata.fileSize)
            XCTAssertGreaterThanOrEqual(loadedMeta.saveDate.timeIntervalSince1970, metadata.saveDate.timeIntervalSince1970 - 1)
            XCTAssertLessThanOrEqual(loadedMeta.saveDate.timeIntervalSince1970, metadata.saveDate.timeIntervalSince1970 + 1)
        case .corrupted, .empty:
            XCTFail("expected success, got \(result)")
        }
    }

    func testMetadataSidecar() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        let now = Date()
        let payload: [UInt8] = [0x11, 0x22, 0x33]
        let bytes = makeNRSVData(payload: payload, formatVersion: 4)
        let metadata = SaveSlotMetadata(
            slotIndex: 1, seed: 7, level: 5, biomeName: "deep",
            depthY: 20, runGold: 1_200, playTimeTicks: 99_999,
            saveDate: now, formatVersion: 4, fileSize: bytes.count
        )

        try store.save(slot: 1, runBytes: Array(bytes), metadata: metadata)

        let store2 = SaveStore(directory: dir)
        let result = try store2.load(slot: 1)
        switch result {
        case .success(_, let loadedMeta):
            XCTAssertEqual(loadedMeta.slotIndex, 1)
            XCTAssertEqual(loadedMeta.seed, 7)
            XCTAssertEqual(loadedMeta.level, 5)
            XCTAssertEqual(loadedMeta.biomeName, "deep")
            XCTAssertEqual(loadedMeta.depthY, 20)
            XCTAssertEqual(loadedMeta.runGold, 1_200)
            XCTAssertEqual(loadedMeta.playTimeTicks, 99_999)
            XCTAssertEqual(loadedMeta.formatVersion, 4)
            XCTAssertEqual(loadedMeta.fileSize, bytes.count)
            XCTAssertGreaterThanOrEqual(loadedMeta.saveDate.timeIntervalSince1970, now.timeIntervalSince1970 - 1)
            XCTAssertLessThanOrEqual(loadedMeta.saveDate.timeIntervalSince1970, now.timeIntervalSince1970 + 1)
        case .corrupted, .empty:
            XCTFail("expected success")
        }
    }

    func testListEmptyThenSave() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        XCTAssertEqual(store.slotStatuses(), SaveSlotStatus.allEmpty)

        let payload: [UInt8] = [0x01]
        let bytes = makeNRSVData(payload: payload, formatVersion: 4)
        try store.save(slot: 1, runBytes: Array(bytes), metadata: SaveSlotMetadata(
            slotIndex: 1, seed: 0, level: 1, biomeName: "start",
            depthY: 0, runGold: 0, playTimeTicks: 0, saveDate: Date(),
            formatVersion: 4, fileSize: bytes.count
        ))

        let statuses = store.slotStatuses()
        XCTAssertEqual(statuses[0].metadata?.slotIndex, 1)
        XCTAssertEqual(statuses[1], .empty)
        XCTAssertEqual(statuses[2], .empty)
    }

    func testCorruptFileIgnored() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        // Write valid data first (creates both .nrsv and .meta.json)
        let payload: [UInt8] = [0xFF, 0xEE, 0xDD]
        let bytes = makeNRSVData(payload: payload, formatVersion: 4)
        let meta = SaveSlotMetadata(slotIndex: 3, seed: 1, level: 1, biomeName: "x",
            depthY: 0, runGold: 0, playTimeTicks: 0, saveDate: Date(),
            formatVersion: 4, fileSize: bytes.count)
        try store.save(slot: 3, runBytes: Array(bytes), metadata: meta)

        // Corrupt the .nrsv by overwriting with garbage (wrong magic, too short)
        try Data([0xDE, 0xAD, 0xBE, 0xEF]).write(to: store.slotDataURL(3), options: .atomic)

        let result = try store.load(slot: 3)
        switch result {
        case .corrupted:
            break
        case .success, .empty:
            XCTFail("expected corrupted")
        }
    }

    func testDeleteSlot() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        let payload: [UInt8] = [0x01]
        let bytes = makeNRSVData(payload: payload, formatVersion: 4)
        try store.save(slot: 1, runBytes: Array(bytes), metadata: SaveSlotMetadata(
            slotIndex: 1, seed: 0, level: 1, biomeName: "start",
            depthY: 0, runGold: 0, playTimeTicks: 0, saveDate: Date(),
            formatVersion: 4, fileSize: bytes.count
        ))
        XCTAssertNotNil(store.slotStatuses()[0].metadata)

        try store.delete(slot: 1)
        XCTAssertEqual(store.slotStatuses(), SaveSlotStatus.allEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.slotDataURL(1).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.slotMetaURL(1).path))
    }

    func testInvalidSlotRejected() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        let metadata = SaveSlotMetadata(slotIndex: 1, seed: 0, level: 1, biomeName: "x",
            depthY: 0, runGold: 0, playTimeTicks: 0, saveDate: Date(),
            formatVersion: 4, fileSize: 0)

        XCTAssertThrowsError(try store.save(slot: 0, runBytes: [], metadata: metadata)) { error in
            guard case SaveStoreError.invalidSlot(0) = error else {
                XCTFail("expected invalidSlot(0), got \(error)")
                return
            }
        }

        XCTAssertThrowsError(try store.save(slot: 4, runBytes: [], metadata: metadata)) { error in
            guard case SaveStoreError.invalidSlot(4) = error else {
                XCTFail("expected invalidSlot(4), got \(error)")
                return
            }
        }
    }

    func testTmpFileIgnored() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        // Ensure directory exists first (save() would do this, but we're writing .tmp directly)
        let payload1 = makeNRSVData(payload: [0x00])
        try store.save(slot: 1, runBytes: Array(payload1), metadata: SaveSlotMetadata(
            slotIndex: 1, seed: 0, level: 1, biomeName: "x",
            depthY: 0, runGold: 0, playTimeTicks: 0, saveDate: Date(),
            formatVersion: 4, fileSize: payload1.count
        ))

        // Stray .tmp should never appear in slotStatuses or load
        try Data([0x00]).write(to: store.slotTmpURL(2), options: .atomic)
        let statuses = store.slotStatuses()
        XCTAssertNotNil(statuses[0].metadata) // slot 1 exists
        XCTAssertEqual(statuses[1], .empty) // slot 2's .tmp is ignored
        if case .empty = try store.load(slot: 2) {
            // success
        } else {
            XCTFail("expected .empty")
        }
    }

    func testCorruptFormatVersion() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        // Valid payload but formatVersion in header = 999 (sidecar has 4)
        var bytes = makeNRSVData(payload: [0xAA, 0xBB], formatVersion: 4)
        var byteArray = Array(bytes)
        // Corrupt format version at bytes 4-5 to 999
        byteArray[4] = 0xE7 // 999 & 0xFF
        byteArray[5] = 0x03 // (999 >> 8) & 0xFF
        bytes = Data(byteArray)

        let metadata = SaveSlotMetadata(
            slotIndex: 1, seed: 1, level: 1, biomeName: "x",
            depthY: 0, runGold: 0, playTimeTicks: 0, saveDate: Date(),
            formatVersion: 4, fileSize: bytes.count
        )
        try store.save(slot: 1, runBytes: Array(bytes), metadata: metadata)

        // Overwrite with corrupted format version
        try bytes.write(to: store.slotDataURL(1), options: .atomic)

        let result = try store.load(slot: 1)
        switch result {
        case .corrupted:
            break
        case .success, .empty:
            XCTFail("expected corrupted for format version mismatch")
        }
    }

    func testCorruptPayloadSize() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        // Valid header but payload length at bytes 12-15 doesn't match actual data
        var bytes = makeNRSVData(payload: [0xAA, 0xBB], formatVersion: 4)
        var byteArray = Array(bytes)
        // Corrupt payload length at bytes 12-15 to 999
        byteArray[12] = 0xE7; byteArray[13] = 0x03; byteArray[14] = 0x00; byteArray[15] = 0x00
        bytes = Data(byteArray)

        let metadata = SaveSlotMetadata(
            slotIndex: 1, seed: 1, level: 1, biomeName: "x",
            depthY: 0, runGold: 0, playTimeTicks: 0, saveDate: Date(),
            formatVersion: 4, fileSize: bytes.count
        )
        try store.save(slot: 1, runBytes: Array(bytes), metadata: metadata)

        // Overwrite with corrupted payload size
        try bytes.write(to: store.slotDataURL(1), options: .atomic)

        let result = try store.load(slot: 1)
        switch result {
        case .corrupted:
            break
        case .success, .empty:
            XCTFail("expected corrupted for payload size mismatch")
        }
    }

    func testCorruptSlotIndexMismatch() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        // Save valid data for slot 1, but metadata says slotIndex = 2
        let payload: [UInt8] = [0xAA, 0xBB]
        let bytes = makeNRSVData(payload: payload, formatVersion: 4)
        let metadata = SaveSlotMetadata(
            slotIndex: 2,  // MISMATCH: metadata says slot 2, but we're saving to slot 1
            seed: 1, level: 1, biomeName: "x",
            depthY: 0, runGold: 0, playTimeTicks: 0, saveDate: Date(),
            formatVersion: 4, fileSize: bytes.count
        )
        try store.save(slot: 1, runBytes: Array(bytes), metadata: metadata)

        let result = try store.load(slot: 1)
        switch result {
        case .corrupted:
            break
        case .success, .empty:
            XCTFail("expected corrupted for slotIndex mismatch")
        }
    }

    func testCorruptFileSizeMismatch() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        // Save valid data for slot 1, then make the sidecar's fileSize disagree
        // (save refuses a mismatched fileSize, so the sidecar is written directly).
        let payload: [UInt8] = [0xAA, 0xBB]
        let bytes = makeNRSVData(payload: payload, formatVersion: 4)
        let metadata = SaveSlotMetadata(
            slotIndex: 1,
            seed: 1, level: 1, biomeName: "x",
            depthY: 0, runGold: 0, playTimeTicks: 0, saveDate: Date(),
            formatVersion: 4, fileSize: bytes.count
        )
        try store.save(slot: 1, runBytes: Array(bytes), metadata: metadata)
        var mismatched = metadata
        mismatched.fileSize = bytes.count + 999  // MISMATCH: fileSize != actual data.count
        try writeSidecar(store, slot: 1, mismatched)

        let result = try store.load(slot: 1)
        switch result {
        case .corrupted:
            break
        case .success, .empty:
            XCTFail("expected corrupted for fileSize mismatch")
        }
    }

    // MARK: - slotStatuses

    private let fixtureDate = Date(timeIntervalSince1970: 1_765_000_000)

    @discardableResult
    private func saveValid(
        _ store: SaveStore, slot: Int, seed: UInt64 = 1, payload: [UInt8] = [0xAA, 0xBB, 0xCC]
    ) throws -> SaveSlotMetadata {
        let bytes = makeNRSVData(payload: payload, formatVersion: 4)
        let metadata = SaveSlotMetadata(
            slotIndex: slot, seed: seed, level: 2, biomeName: "caves",
            depthY: 7, runGold: 30, playTimeTicks: 600, saveDate: fixtureDate,
            formatVersion: 4, fileSize: bytes.count
        )
        try store.save(slot: slot, runBytes: Array(bytes), metadata: metadata)
        return metadata
    }

    private func writeSidecar(_ store: SaveStore, slot: Int, _ metadata: SaveSlotMetadata) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(metadata).write(to: store.slotMetaURL(slot), options: .atomic)
    }

    private func statusCase(_ status: SaveSlotStatus) -> String {
        switch status {
        case .empty: return "empty"
        case .occupied: return "occupied"
        case .corrupted: return "corrupted"
        }
    }

    private func loadCase(_ result: LoadResult) -> String {
        switch result {
        case .empty: return "empty"
        case .success: return "occupied"
        case .corrupted: return "corrupted"
        }
    }

    /// Damage applied to a valid slot-2 save. Each entry leaves slot 2 unloadable.
    private var corruptionFixtures: [(name: String, damage: (SaveStore, SaveSlotMetadata) throws -> Void)] {
        [
            ("bad magic", { store, _ in
                var bytes = try Data(contentsOf: store.slotDataURL(2))
                bytes[0] = 0x00
                try bytes.write(to: store.slotDataURL(2), options: .atomic)
            }),
            ("truncated by one byte", { store, _ in
                let bytes = try Data(contentsOf: store.slotDataURL(2))
                try bytes.dropLast().write(to: store.slotDataURL(2), options: .atomic)
            }),
            ("garbage sidecar", { store, _ in
                try Data("{garbage".utf8).write(to: store.slotMetaURL(2), options: .atomic)
            }),
            ("missing sidecar", { store, _ in
                try FileManager.default.removeItem(at: store.slotMetaURL(2))
            }),
        ]
    }

    /// Further damage that only the cross-checks catch.
    private var crossCheckFixtures: [(name: String, damage: (SaveStore, SaveSlotMetadata) throws -> Void)] {
        [
            ("format version mismatch", { store, meta in
                var changed = meta
                changed.formatVersion = 5
                try self.writeSidecar(store, slot: 2, changed)
            }),
            ("slot index mismatch", { store, meta in
                var changed = meta
                changed.slotIndex = 3
                try self.writeSidecar(store, slot: 2, changed)
            }),
            ("file size mismatch", { store, meta in
                var changed = meta
                changed.fileSize += 999
                try self.writeSidecar(store, slot: 2, changed)
            }),
            ("negative sidecar file size", { store, meta in
                var changed = meta
                changed.fileSize = -1
                try self.writeSidecar(store, slot: 2, changed)
            }),
            ("file shorter than the header", { store, _ in
                try Data([0x4E, 0x52, 0x53, 0x56, 0x04]).write(to: store.slotDataURL(2), options: .atomic)
            }),
            ("preview key of the wrong type", { store, _ in
                let sidecar = try Data(contentsOf: store.slotMetaURL(2))
                var fields = try XCTUnwrap(JSONSerialization.jsonObject(with: sidecar) as? [String: Any])
                fields["health"] = "x"
                try JSONSerialization.data(withJSONObject: fields).write(to: store.slotMetaURL(2), options: .atomic)
            }),
        ]
    }

    func testLegacySidecarWithoutPreviewKeysIsOccupied() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        let bytes = makeNRSVData(payload: [0xAA, 0xBB, 0xCC], formatVersion: 4)
        XCTAssertEqual(bytes.count, 27)
        let sidecar = """
            {"slotIndex":1,"seed":"7","level":2,"biomeName":"caves","depthY":7,"runGold":30,\
            "playTimeTicks":600,"saveDate":"2025-12-06T05:46:40Z","formatVersion":4,"fileSize":27}
            """
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try bytes.write(to: store.slotDataURL(1), options: .atomic)
        try Data(sidecar.utf8).write(to: store.slotMetaURL(1), options: .atomic)

        guard case .occupied(let metadata) = store.slotStatuses()[0] else {
            return XCTFail("expected .occupied, got \(store.slotStatuses()[0])")
        }
        XCTAssertEqual(metadata.seed, 7)
        XCTAssertNil(metadata.health)
        XCTAssertNil(metadata.maxHealth)
        XCTAssertNil(metadata.wandSummary)
        guard case .success(let loaded, let loadedMetadata) = try store.load(slot: 1) else {
            return XCTFail("expected .success from load")
        }
        XCTAssertEqual(loaded, bytes)
        XCTAssertEqual(loadedMetadata, metadata)
    }

    func testPreviewKeysOmittedWhenNil() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        try saveValid(store, slot: 1)

        let sidecar = try Data(contentsOf: store.slotMetaURL(1))
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: sidecar) as? [String: Any])
        XCTAssertEqual(fields.count, 10, "\(fields.keys.sorted())")
        for key in ["health", "maxHealth", "wandSummary"] {
            XCTAssertNil(fields[key], key)
        }
    }

    func testSlotStatusesEmptyFolder() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.path))
        XCTAssertEqual(store.slotStatuses(), SaveSlotStatus.allEmpty)

        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        XCTAssertEqual(store.slotStatuses(), SaveSlotStatus.allEmpty)
    }

    func testSlotStatusesOccupiedMetadata() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        let metadata = try saveValid(store, slot: 2, seed: 99)

        XCTAssertEqual(store.slotStatuses(), [.empty, .occupied(metadata), .empty])
    }

    func testSlotStatusesCorruptedVariants() throws {
        for fixture in corruptionFixtures {
            let (store, dir) = makeStore()
            defer { cleanup(dir) }

            let slot1 = try saveValid(store, slot: 1, seed: 10)
            let slot2 = try saveValid(store, slot: 2, seed: 20)
            let slot3 = try saveValid(store, slot: 3, seed: 30)
            try fixture.damage(store, slot2)

            XCTAssertEqual(
                store.slotStatuses(), [.occupied(slot1), .corrupted, .occupied(slot3)],
                fixture.name
            )
        }
    }

    func testSlotStatusesIgnoreTmp() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data([0x01]).write(to: store.slotTmpURL(2))
        try Data([0x01]).write(to: dir.appendingPathComponent("slot_2.meta.json.tmp"))

        XCTAssertEqual(store.slotStatuses(), SaveSlotStatus.allEmpty)
    }

    func testSidecarWithoutDataIsEmpty() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        try saveValid(store, slot: 2)
        try FileManager.default.removeItem(at: store.slotDataURL(2))

        XCTAssertTrue(FileManager.default.fileExists(atPath: store.slotMetaURL(2).path))
        XCTAssertEqual(store.slotStatuses(), SaveSlotStatus.allEmpty)
        guard case .empty = try store.load(slot: 2) else {
            return XCTFail("expected .empty from load")
        }
    }

    func testSlotStatusesAgreeWithLoad() throws {
        let fixtures: [(name: String, damage: ((SaveStore, SaveSlotMetadata) throws -> Void)?)] =
            [("valid", nil)]
            + (corruptionFixtures + crossCheckFixtures).map { ($0.name, $0.damage) }

        for fixture in fixtures {
            let (store, dir) = makeStore()
            defer { cleanup(dir) }

            let metadata = try saveValid(store, slot: 2)
            try fixture.damage?(store, metadata)

            XCTAssertEqual(
                statusCase(store.slotStatuses()[1]),
                loadCase(try store.load(slot: 2)),
                fixture.name
            )
            if fixture.damage != nil {
                XCTAssertEqual(statusCase(store.slotStatuses()[1]), "corrupted", fixture.name)
            }
        }

        // Nothing on disk for the slot.
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        XCTAssertEqual(statusCase(store.slotStatuses()[1]), loadCase(try store.load(slot: 2)))
    }

    func testCorruptNegativeSidecarFileSize() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        var metadata = try saveValid(store, slot: 1)
        metadata.fileSize = -1
        try writeSidecar(store, slot: 1, metadata)

        guard case .corrupted(.corruptedSave) = try store.load(slot: 1) else {
            return XCTFail("expected corrupted(.corruptedSave) from load")
        }
        XCTAssertEqual(store.slotStatuses()[0], .corrupted)
    }

    func testValidateOversizeFileSizeDoesNotTrap() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        try saveValid(store, slot: 1)
        let header = Data(try Data(contentsOf: store.slotDataURL(1)).prefix(SaveStore.headerSize))
        let declaredLength: UInt64 = 3

        let tooBig = store.validate(slot: 1, header: header, fileSize: UInt64(UInt32.max) + 25)
        guard case .failure(.corruptedSave) = tooBig else {
            return XCTFail("expected .corruptedSave, got \(tooBig)")
        }

        let wrapsAround = store.validate(
            slot: 1, header: header, fileSize: UInt64(UInt32.max) + 24 + declaredLength
        )
        guard case .failure(.corruptedSave) = wrapsAround else {
            return XCTFail("expected .corruptedSave, got \(wrapsAround)")
        }

        let tooSmall = store.validate(slot: 1, header: header, fileSize: 10)
        guard case .failure(.corruptedSave) = tooSmall else {
            return XCTFail("expected .corruptedSave, got \(tooSmall)")
        }

        let valid = store.validate(slot: 1, header: header, fileSize: 24 + declaredLength)
        guard case .success = valid else {
            return XCTFail("expected success, got \(valid)")
        }
    }

    func testSlotStatusesOversizeSparseFileIsCorrupted() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        let slot1 = try saveValid(store, slot: 1, seed: 10)
        try saveValid(store, slot: 2, seed: 20)
        let slot3 = try saveValid(store, slot: 3, seed: 30)

        // Grow slot 2 to a sparse file past 4 GiB; no load(slot:) here because it
        // would read the whole file. testValidateOversizeFileSizeDoesNotTrap covers
        // the load path through the shared validate.
        let handle = try FileHandle(forWritingTo: store.slotDataURL(2))
        try handle.truncate(atOffset: UInt64(UInt32.max) + 25)
        try handle.close()

        XCTAssertEqual(store.slotStatuses(), [.occupied(slot1), .corrupted, .occupied(slot3)])

        try FileManager.default.removeItem(at: store.slotDataURL(2))
    }

    // MARK: - delete, deleteCorrupted, and the data-file size cap

    /// Slot 2 loses its last byte, so its header and sidecar no longer agree.
    private func corruptSlot2(_ store: SaveStore) throws {
        let bytes = try Data(contentsOf: store.slotDataURL(2))
        try bytes.dropLast().write(to: store.slotDataURL(2), options: .atomic)
    }

    /// Both files of `slot` as they are on disk, for byte-identical comparisons.
    private func slotBytes(_ store: SaveStore, slot: Int) throws -> [Data] {
        [try Data(contentsOf: store.slotDataURL(slot)), try Data(contentsOf: store.slotMetaURL(slot))]
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    /// Writes slot `slot` as a sparse `.nrsv` of exactly `fileSize` bytes whose
    /// header and sidecar both declare that size, so only the size cap can reject it.
    private func makeSelfConsistentSparseSlot(_ store: SaveStore, slot: Int, fileSize: UInt64) throws {
        let metadata = try saveValid(store, slot: slot)
        var header = makeNRSVData(payload: [])
        let declaredPayload = UInt32(fileSize - UInt64(SaveStore.headerSize))
        header[12] = UInt8(declaredPayload & 0xFF)
        header[13] = UInt8((declaredPayload >> 8) & 0xFF)
        header[14] = UInt8((declaredPayload >> 16) & 0xFF)
        header[15] = UInt8((declaredPayload >> 24) & 0xFF)
        try header.write(to: store.slotDataURL(slot), options: .atomic)
        let handle = try FileHandle(forWritingTo: store.slotDataURL(slot))
        try handle.truncate(atOffset: fileSize)
        try handle.close()
        var changed = metadata
        changed.fileSize = Int(fileSize)
        try writeSidecar(store, slot: slot, changed)
    }

    func testDeleteRemovesAllFourFiles() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        try saveValid(store, slot: 1, seed: 10)
        try saveValid(store, slot: 2, seed: 20)
        try saveValid(store, slot: 3, seed: 30)
        try corruptSlot2(store)
        try Data([0x01]).write(to: store.slotTmpURL(2))
        try Data([0x02]).write(to: store.slotMetaTmpURL(2))
        let slot1 = try slotBytes(store, slot: 1)
        let slot3 = try slotBytes(store, slot: 3)

        try store.delete(slot: 2)

        for url in [store.slotDataURL(2), store.slotMetaURL(2), store.slotTmpURL(2), store.slotMetaTmpURL(2)] {
            XCTAssertFalse(exists(url), url.lastPathComponent)
        }
        XCTAssertEqual(try slotBytes(store, slot: 1), slot1)
        XCTAssertEqual(try slotBytes(store, slot: 3), slot3)
        XCTAssertEqual(statusCase(store.slotStatuses()[1]), "empty")
    }

    func testDeleteIgnoresMissingFiles() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        XCTAssertFalse(exists(dir))
        XCTAssertNoThrow(try store.delete(slot: 2))

        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: store.slotMetaURL(2))
        XCTAssertNoThrow(try store.delete(slot: 2))
        XCTAssertFalse(exists(store.slotMetaURL(2)))
    }

    func testDeleteThrowsWhenFolderReadOnly() throws {
        try XCTSkipIf(geteuid() == 0, "root ignores directory permissions")
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        try saveValid(store, slot: 2)
        try corruptSlot2(store)
        try Data([0x01]).write(to: store.slotTmpURL(2))

        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        // Registered after the cleanup defer, so it runs first.
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path) }

        XCTAssertThrowsError(try store.delete(slot: 2)) { error in
            guard case SaveStoreError.writeFailed = error else {
                return XCTFail("expected writeFailed, got \(error)")
            }
        }
        XCTAssertTrue(exists(store.slotDataURL(2)))
        XCTAssertTrue(exists(store.slotMetaURL(2)))
        XCTAssertTrue(exists(store.slotTmpURL(2)))
        XCTAssertEqual(store.slotStatuses()[1], .corrupted)
    }

    func testDeleteInvalidSlotThrowsInvalidSlot() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        for slot in [0, 4] {
            XCTAssertThrowsError(try store.delete(slot: slot)) { error in
                guard case SaveStoreError.invalidSlot(slot) = error else {
                    return XCTFail("expected invalidSlot(\(slot)), got \(error)")
                }
            }
            XCTAssertThrowsError(try store.deleteCorrupted(slot: slot)) { error in
                guard case SaveStoreError.invalidSlot(slot) = error else {
                    return XCTFail("expected invalidSlot(\(slot)), got \(error)")
                }
            }
        }
    }

    func testDeleteStopsAtFirstFailureLeavingSlotEmpty() throws {
        final class FailingRemoveFileManager: FileManager {
            let failing: Set<String>

            init(failing: Set<String>) {
                self.failing = failing
                super.init()
            }

            override func removeItem(at url: URL) throws {
                if failing.contains(url.lastPathComponent) {
                    throw CocoaError(.fileWriteNoPermission)
                }
                try super.removeItem(at: url)
            }
        }

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { cleanup(dir) }
        let store = SaveStore(
            directory: dir, fileManager: FailingRemoveFileManager(failing: ["slot_2.meta.json"])
        )
        try saveValid(store, slot: 2)
        try corruptSlot2(store)
        try Data([0x01]).write(to: store.slotTmpURL(2))
        try Data([0x02]).write(to: store.slotMetaTmpURL(2))

        XCTAssertThrowsError(try store.delete(slot: 2)) { error in
            guard case SaveStoreError.writeFailed = error else {
                return XCTFail("expected writeFailed, got \(error)")
            }
        }
        XCTAssertFalse(exists(store.slotDataURL(2)))
        XCTAssertTrue(exists(store.slotMetaURL(2)))
        XCTAssertTrue(exists(store.slotTmpURL(2)))
        XCTAssertTrue(exists(store.slotMetaTmpURL(2)))
        XCTAssertEqual(store.slotStatuses()[1], .empty)
    }

    func testDeleteCorruptedSkipsSlotThatTurnedOccupied() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        try saveValid(store, slot: 2)
        let before = try slotBytes(store, slot: 2)

        XCTAssertFalse(try store.deleteCorrupted(slot: 2))
        XCTAssertEqual(try slotBytes(store, slot: 2), before)
    }

    func testDeleteCorruptedSkipsSlotThatTurnedEmpty() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        try saveValid(store, slot: 2)
        try FileManager.default.removeItem(at: store.slotDataURL(2))
        let sidecar = try Data(contentsOf: store.slotMetaURL(2))

        XCTAssertFalse(try store.deleteCorrupted(slot: 2))
        XCTAssertEqual(try Data(contentsOf: store.slotMetaURL(2)), sidecar)
    }

    func testDeleteCorruptedDeletesCorruptedSlot() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        try saveValid(store, slot: 2)
        try corruptSlot2(store)

        XCTAssertTrue(try store.deleteCorrupted(slot: 2))
        XCTAssertFalse(exists(store.slotDataURL(2)))
        XCTAssertFalse(exists(store.slotMetaURL(2)))
        XCTAssertEqual(store.slotStatuses(), SaveSlotStatus.allEmpty)
    }

    func testOverCapSelfConsistentFileIsCorrupted() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        try makeSelfConsistentSparseSlot(store, slot: 2, fileSize: SaveStore.maximumDataFileBytes + 1)

        XCTAssertEqual(store.slotStatuses()[1], .corrupted)
        guard case .corrupted(.corruptedSave) = try store.load(slot: 2) else {
            return XCTFail("expected corrupted(.corruptedSave) from load")
        }

        // load must decide from the size alone: an unreadable file still reports
        // .corruptedSave, never .readFailed.
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: store.slotDataURL(2).path)
        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o644], ofItemAtPath: store.slotDataURL(2).path
            )
        }
        guard case .corrupted(.corruptedSave) = try store.load(slot: 2) else {
            return XCTFail("expected corrupted(.corruptedSave) without opening the file")
        }
    }

    func testFileExactlyAtCapIsNotRejectedOnSize() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        try makeSelfConsistentSparseSlot(store, slot: 2, fileSize: SaveStore.maximumDataFileBytes)

        guard case .occupied = store.slotStatuses()[1] else {
            return XCTFail("expected occupied at exactly the cap")
        }
        guard case .success(let data, _) = try store.load(slot: 2) else {
            return XCTFail("expected success at exactly the cap")
        }
        XCTAssertEqual(UInt64(data.count), SaveStore.maximumDataFileBytes)
    }

    // MARK: - Run kind: streamed (NRSW) slots

    /// An NRSW header (magic, format version 1, terrain version 0) followed by
    /// `payload`; the store reads no further than the format version.
    private func makeNRSWData(payload: [UInt8]) -> Data {
        Data([0x4E, 0x52, 0x53, 0x57, 1, 0, 0, 0] + payload)
    }

    private func streamedMetadata(slot: Int, fileSize: Int) -> SaveSlotMetadata {
        SaveSlotMetadata(
            slotIndex: slot, seed: 9, level: 0, biomeName: "Fungal Depths",
            depthY: 2_048, runGold: 0, playTimeTicks: 900, saveDate: fixtureDate,
            formatVersion: 1, fileSize: fileSize, runKind: .streamed
        )
    }

    /// Writes slot `slot` as a sparse NRSW file of exactly `fileSize` bytes (its
    /// header, then zeros) with a streamed sidecar declaring that size.
    private func makeStreamedSparseSlot(_ store: SaveStore, slot: Int, fileSize: UInt64) throws {
        try FileManager.default.createDirectory(at: store.savesDirectory, withIntermediateDirectories: true)
        try makeNRSWData(payload: []).write(to: store.slotDataURL(slot), options: .atomic)
        let handle = try FileHandle(forWritingTo: store.slotDataURL(slot))
        try handle.truncate(atOffset: fileSize)
        try handle.close()
        try writeSidecar(store, slot: slot, streamedMetadata(slot: slot, fileSize: Int(fileSize)))
    }

    private func sidecarFields(_ store: SaveStore, slot: Int) throws -> [String: Any] {
        let sidecar = try Data(contentsOf: store.slotMetaURL(slot))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: sidecar) as? [String: Any])
    }

    func testStreamedSidecarRoundTripsRunKindAndDepth() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        let bytes = makeNRSWData(payload: [0xAA, 0xBB, 0xCC])
        let metadata = streamedMetadata(slot: 2, fileSize: bytes.count)
        try store.save(slot: 2, runBytes: Array(bytes), metadata: metadata)

        XCTAssertEqual(try sidecarFields(store, slot: 2)["runKind"] as? String, "streamed")
        XCTAssertEqual(store.slotStatuses()[1], .occupied(metadata))
        guard case .success(let loaded, let loadedMetadata) = try store.load(slot: 2) else {
            return XCTFail("expected .success from load")
        }
        XCTAssertEqual(loaded, bytes)
        XCTAssertEqual(loadedMetadata, metadata)
        XCTAssertEqual(loadedMetadata.runKind, .streamed)
        XCTAssertEqual(loadedMetadata.depthY, 2_048)
    }

    func testSidecarWithoutRunKindDecodesAsCave() throws {
        let sidecar = """
            {"slotIndex":1,"seed":"7","level":2,"biomeName":"caves","depthY":7,"runGold":30,\
            "playTimeTicks":600,"saveDate":"2025-12-06T05:46:40Z","formatVersion":4,"fileSize":27}
            """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let metadata = try decoder.decode(SaveSlotMetadata.self, from: Data(sidecar.utf8))
        XCTAssertEqual(metadata.runKind, .cave)
    }

    func testCaveSidecarHasNoRunKindKey() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        let metadata = try saveValid(store, slot: 1)
        XCTAssertEqual(metadata.runKind, .cave)
        XCTAssertNil(try sidecarFields(store, slot: 1)["runKind"])
        let encoded = try JSONEncoder().encode(metadata)
        XCTAssertFalse(String(decoding: encoded, as: UTF8.self).contains("runKind"))
    }

    func testMetadataWithoutSanctuaryKeyDecodesNil() throws {
        let sidecar = """
            {"slotIndex":1,"seed":"7","level":2,"biomeName":"caves","depthY":7,"runGold":30,\
            "playTimeTicks":600,"saveDate":"2025-12-06T05:46:40Z","formatVersion":4,"fileSize":27}
            """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let metadata = try decoder.decode(SaveSlotMetadata.self, from: Data(sidecar.utf8))
        XCTAssertNil(metadata.sanctuaryNextLevel)
    }

    func testSanctuaryNextLevelRoundTripsAndOnlyThatSidecarHasTheKey() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        let plain = try saveValid(store, slot: 1)
        XCTAssertNil(plain.sanctuaryNextLevel)
        XCTAssertNil(try sidecarFields(store, slot: 1)["sanctuaryNextLevel"])
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(plain), as: UTF8.self).contains("sanctuary"))

        var sanctuary = plain
        sanctuary.sanctuaryNextLevel = 3
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(SaveSlotMetadata.self, from: try encoder.encode(sanctuary))
        XCTAssertEqual(decoded.sanctuaryNextLevel, 3)
        XCTAssertEqual(decoded, sanctuary)
    }

    func testUnknownRunKindIsCorrupted() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        try saveValid(store, slot: 1)
        var fields = try sidecarFields(store, slot: 1)
        fields["runKind"] = "dungeon"
        try JSONSerialization.data(withJSONObject: fields).write(to: store.slotMetaURL(1), options: .atomic)

        XCTAssertEqual(store.slotStatuses()[0], .corrupted)
        guard case .corrupted(.jsonDecodeFailed) = try store.load(slot: 1) else {
            return XCTFail("expected corrupted(.jsonDecodeFailed) from load")
        }
    }

    func testStreamedFilePastTheCaveCapIsOccupiedAndLoads() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        let fileSize = SaveStore.maximumDataFileBytes + 1
        try makeStreamedSparseSlot(store, slot: 3, fileSize: fileSize)

        XCTAssertEqual(store.slotStatuses()[2], .occupied(streamedMetadata(slot: 3, fileSize: Int(fileSize))))
        guard case .success(let data, let metadata) = try store.load(slot: 3) else {
            return XCTFail("expected success for a streamed file past the Cave cap")
        }
        XCTAssertEqual(UInt64(data.count), fileSize)
        XCTAssertEqual(metadata.runKind, .streamed)
    }

    func testCaveFilePastTheCaveCapIsCorruptedWithoutFullRead() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        try makeSelfConsistentSparseSlot(store, slot: 2, fileSize: SaveStore.maximumDataFileBytes + 1)

        XCTAssertEqual(store.slotStatuses()[1], .corrupted)
        guard case .corrupted(.corruptedSave) = try store.load(slot: 2) else {
            return XCTFail("expected corrupted(.corruptedSave) from load")
        }
    }

    func testStreamedFilePastTheStreamedCapNeverReportsReadFailed() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        try makeStreamedSparseSlot(store, slot: 1, fileSize: SaveStore.maximumStreamedDataFileBytes + 1)

        XCTAssertEqual(store.slotStatuses()[0], .corrupted)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: store.slotDataURL(1).path)
        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o644], ofItemAtPath: store.slotDataURL(1).path
            )
        }
        guard case .corrupted(.corruptedSave) = try store.load(slot: 1) else {
            return XCTFail("expected corrupted(.corruptedSave), never .readFailed")
        }
    }

    func testRunKindMagicMismatchIsCorrupted() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        // NRSV bytes with a streamed sidecar.
        let cave = try saveValid(store, slot: 1)
        try writeSidecar(store, slot: 1, streamedMetadata(slot: 1, fileSize: cave.fileSize))
        // NRSW bytes with a Cave sidecar.
        let bytes = makeNRSWData(payload: [0xAA])
        try store.save(slot: 2, runBytes: Array(bytes), metadata: streamedMetadata(slot: 2, fileSize: bytes.count))
        try writeSidecar(store, slot: 2, SaveSlotMetadata(
            slotIndex: 2, seed: 9, level: 0, biomeName: "x", depthY: 0, runGold: 0, playTimeTicks: 0,
            saveDate: fixtureDate, formatVersion: 1, fileSize: bytes.count
        ))

        XCTAssertEqual(store.slotStatuses(), [.corrupted, .corrupted, .empty])
        for slot in 1...2 {
            guard case .corrupted(.corruptedSave) = try store.load(slot: slot) else {
                return XCTFail("expected corrupted(.corruptedSave) from load of slot \(slot)")
            }
        }
    }

    func testSaveAcceptsStreamedBytesPastTheCaveCap() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        let bytes = makeNRSWData(payload: [UInt8](repeating: 0, count: Int(SaveStore.maximumDataFileBytes)))
        try store.save(slot: 1, runBytes: Array(bytes), metadata: streamedMetadata(slot: 1, fileSize: bytes.count))
        guard case .occupied = store.slotStatuses()[0] else {
            return XCTFail("expected occupied")
        }
    }

    func testRefusedSaveLeavesSlotFilesByteIdentical() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        let existing = try saveValid(store, slot: 1)
        let before = try slotBytes(store, slot: 1)

        let overCap = Array(makeNRSVData(payload: [UInt8](repeating: 0, count: 16 * 1024 * 1024 + 1)))
        XCTAssertEqual(UInt64(overCap.count), SaveStore.maximumDataFileBytes + 1)
        var overCapMetadata = existing
        overCapMetadata.fileSize = overCap.count
        XCTAssertThrowsError(try store.save(slot: 1, runBytes: overCap, metadata: overCapMetadata)) { error in
            guard case SaveStoreError.oversizedData(overCap.count) = error else {
                return XCTFail("expected .oversizedData, got \(error)")
            }
        }

        let streamedBytes = Array(makeNRSWData(payload: [0xAA, 0xBB, 0xCC]))
        let refused: [(name: String, bytes: [UInt8], metadata: SaveSlotMetadata)] = [
            ("NRSW bytes, Cave sidecar", streamedBytes, existing),
            ("NRSV bytes, streamed sidecar", Array(makeNRSVData(payload: [0xAA])),
             streamedMetadata(slot: 1, fileSize: 25)),
            ("unknown magic", [UInt8](repeating: 0x4E, count: existing.fileSize), existing),
            ("fileSize mismatch", streamedBytes, streamedMetadata(slot: 1, fileSize: streamedBytes.count + 1)),
        ]
        for (name, bytes, metadata) in refused {
            XCTAssertThrowsError(try store.save(slot: 1, runBytes: bytes, metadata: metadata), name) { error in
                guard case SaveStoreError.corruptedSave = error else {
                    return XCTFail("\(name): expected .corruptedSave, got \(error)")
                }
            }
        }

        XCTAssertEqual(try slotBytes(store, slot: 1), before)
        XCTAssertFalse(exists(store.slotTmpURL(1)))
        XCTAssertFalse(exists(store.slotMetaTmpURL(1)))
    }

    // MARK: - Run identity (sidecar only)

    /// The sidecar `saveValid(store, slot: 1)` writes. The store's encoder sets
    /// no `.sortedKeys`, so Foundation does not promise the key order: the
    /// comparison is the parsed object plus the byte count.
    private let caveSidecarWithoutIdentity = """
        {"slotIndex":1,"seed":"1","level":2,"biomeName":"caves","depthY":7,"runGold":30,\
        "playTimeTicks":600,"saveDate":"2025-12-06T05:46:40Z","formatVersion":4,"fileSize":27}
        """

    func testCaveSidecarWithoutIdentityIsByteIdentical() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        let metadata = try saveValid(store, slot: 1)
        XCTAssertNil(metadata.runIdentity)

        let sidecar = try Data(contentsOf: store.slotMetaURL(1))
        let pinned = Data(caveSidecarWithoutIdentity.utf8)
        XCTAssertEqual(sidecar.count, pinned.count)
        XCTAssertFalse(String(decoding: sidecar, as: UTF8.self).contains("runIdentity"))
        let written = try XCTUnwrap(JSONSerialization.jsonObject(with: sidecar) as? NSDictionary)
        let expected = try XCTUnwrap(JSONSerialization.jsonObject(with: pinned) as? NSDictionary)
        XCTAssertEqual(written, expected)
    }

    func testSidecarIdentityRoundTripsThroughStore() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        let identity = try XCTUnwrap(UUID(uuidString: "6F1C2A4E-9B3D-4E57-8A21-0C5D7E9F1B23"))
        let bytes = makeNRSVData(payload: [0xAA, 0xBB, 0xCC], formatVersion: 4)
        let metadata = SaveSlotMetadata(
            slotIndex: 2, seed: 5, level: 2, biomeName: "caves",
            depthY: 7, runGold: 30, playTimeTicks: 600, saveDate: fixtureDate,
            formatVersion: 4, fileSize: bytes.count, runIdentity: identity
        )
        try store.save(slot: 2, runBytes: Array(bytes), metadata: metadata)

        XCTAssertEqual(try sidecarFields(store, slot: 2)["runIdentity"] as? String, identity.uuidString)
        XCTAssertEqual(store.slotStatuses()[1].metadata?.runIdentity, identity)
        XCTAssertEqual(store.slotStatuses()[1], .occupied(metadata))
        guard case .success(let loaded, let loadedMetadata) = try store.load(slot: 2) else {
            return XCTFail("expected .success from load")
        }
        XCTAssertEqual(loaded, bytes)
        XCTAssertEqual(loadedMetadata, metadata)
        XCTAssertEqual(loadedMetadata.runIdentity, identity)
    }

    func testLegacySidecarDecodesNilIdentity() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        let bytes = makeNRSVData(payload: [0xAA, 0xBB, 0xCC], formatVersion: 4)
        let sidecar = """
            {"slotIndex":1,"seed":"7","level":2,"biomeName":"caves","depthY":7,"runGold":30,\
            "playTimeTicks":600,"saveDate":"2025-12-06T05:46:40Z","formatVersion":4,"fileSize":27,\
            "health":40,"maxHealth":100,"wandSummary":"Firebolt +2"}
            """
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try bytes.write(to: store.slotDataURL(1), options: .atomic)
        try Data(sidecar.utf8).write(to: store.slotMetaURL(1), options: .atomic)

        guard case .occupied(let metadata) = store.slotStatuses()[0] else {
            return XCTFail("expected .occupied, got \(store.slotStatuses()[0])")
        }
        XCTAssertNil(metadata.runIdentity)
        XCTAssertEqual(metadata.runKind, .cave)
        guard case .success(_, let loadedMetadata) = try store.load(slot: 1) else {
            return XCTFail("expected .success from load")
        }
        XCTAssertNil(loadedMetadata.runIdentity)
    }

    func testGarbledIdentityReadsAsCorrupted() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        try saveValid(store, slot: 1)
        var fields = try sidecarFields(store, slot: 1)
        fields["runIdentity"] = "not-a-uuid"
        try JSONSerialization.data(withJSONObject: fields).write(to: store.slotMetaURL(1), options: .atomic)

        XCTAssertEqual(store.slotStatuses()[0], .corrupted)
        guard case .corrupted(.jsonDecodeFailed) = try store.load(slot: 1) else {
            return XCTFail("expected corrupted(.jsonDecodeFailed) from load")
        }
    }
}