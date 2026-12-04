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

        // listSlots should show slot 2
        let slots = store.listSlots()
        XCTAssertEqual(slots.count, 1)
        XCTAssertEqual(slots[0].slotIndex, 2)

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

        XCTAssertEqual(store.listSlots().count, 0)

        let payload: [UInt8] = [0x01]
        let bytes = makeNRSVData(payload: payload, formatVersion: 4)
        try store.save(slot: 1, runBytes: Array(bytes), metadata: SaveSlotMetadata(
            slotIndex: 1, seed: 0, level: 1, biomeName: "start",
            depthY: 0, runGold: 0, playTimeTicks: 0, saveDate: Date(),
            formatVersion: 4, fileSize: bytes.count
        ))

        let slots = store.listSlots()
        XCTAssertEqual(slots.count, 1)
        XCTAssertEqual(slots[0].slotIndex, 1)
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
        XCTAssertEqual(store.listSlots().count, 1)

        try store.delete(slot: 1)
        XCTAssertEqual(store.listSlots().count, 0)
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

        // Stray .tmp should never appear in listSlots or load
        try Data([0x00]).write(to: store.slotTmpURL(2), options: .atomic)
        XCTAssertEqual(store.listSlots().count, 1) // slot 1 exists, slot 2's .tmp is ignored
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

        // Save valid data for slot 1, but metadata says fileSize != actual
        let payload: [UInt8] = [0xAA, 0xBB]
        let bytes = makeNRSVData(payload: payload, formatVersion: 4)
        let metadata = SaveSlotMetadata(
            slotIndex: 1,
            seed: 1, level: 1, biomeName: "x",
            depthY: 0, runGold: 0, playTimeTicks: 0, saveDate: Date(),
            formatVersion: 4, fileSize: bytes.count + 999  // MISMATCH: fileSize != actual data.count
        )
        try store.save(slot: 1, runBytes: Array(bytes), metadata: metadata)

        let result = try store.load(slot: 1)
        switch result {
        case .corrupted:
            break
        case .success, .empty:
            XCTFail("expected corrupted for fileSize mismatch")
        }
    }
}