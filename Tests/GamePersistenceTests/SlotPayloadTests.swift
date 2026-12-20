import Foundation
import XCTest
@testable import GamePersistence

final class SlotPayloadTests: XCTestCase {

    // MARK: - Fixtures

    private func makeStore(dataReadObserver: SlotDataReadObserver? = nil) -> (SaveStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        return (SaveStore(directory: dir, dataReadObserver: dataReadObserver), dir)
    }

    private func cleanup(_ dir: URL) {
        if FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.removeItem(at: dir)
        }
    }

    /// A Cave Run file: a 24-byte NRSV header (format version 4) declaring
    /// `payload`'s length, then `payload`.
    private func makeNRSVBytes(payload: [UInt8]) -> [UInt8] {
        var header = [UInt8](repeating: 0, count: SaveStore.headerSize)
        header[0] = 0x4E; header[1] = 0x52; header[2] = 0x53; header[3] = 0x56
        header[4] = 4
        let count = UInt32(payload.count)
        header[12] = UInt8(count & 0xFF)
        header[13] = UInt8((count >> 8) & 0xFF)
        header[14] = UInt8((count >> 16) & 0xFF)
        header[15] = UInt8((count >> 24) & 0xFF)
        return header + payload
    }

    private func caveMetadata(slot: Int, fileSize: Int) -> SaveSlotMetadata {
        SaveSlotMetadata(
            slotIndex: slot, seed: 7, level: 2, biomeName: "caves",
            depthY: 10, runGold: 40, playTimeTicks: 1_200,
            saveDate: Date(timeIntervalSince1970: 1_700_000_000), formatVersion: 4, fileSize: fileSize
        )
    }

    /// Saves a valid Cave Run with `payload` in `slot` through the store and
    /// returns the bytes written.
    @discardableResult
    private func saveCave(_ store: SaveStore, slot: Int, payload: [UInt8]) throws -> [UInt8] {
        let bytes = makeNRSVBytes(payload: payload)
        try store.save(slot: slot, runBytes: bytes, metadata: caveMetadata(slot: slot, fileSize: bytes.count))
        return bytes
    }

    private struct NotOpened: Error {
        let opening: SlotPayloadOpening
    }

    private func openedPayload(_ store: SaveStore, slot: Int) throws -> SlotPayload {
        let opening = try store.openPayload(slot: slot)
        guard case .opened(let payload) = opening else {
            throw NotOpened(opening: opening)
        }
        return payload
    }

    // MARK: - Pinning

    func testHandleOpenedBeforeSaveReadsTheReplacedFilesOldBytes() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        let first = try saveCave(store, slot: 1, payload: [0x11, 0x22, 0x33])

        let payload = try openedPayload(store, slot: 1)
        let second = try saveCave(store, slot: 1, payload: [0x99, 0x88, 0x77, 0x66, 0x55, 0x44, 0x33])
        XCTAssertNotEqual(first.count, second.count)

        XCTAssertEqual(try payload.readBytes(), first)
        XCTAssertNotNil(store.slotFileIdentity(slot: 1))
        XCTAssertNotEqual(store.slotFileIdentity(slot: 1), payload.identity)
        guard case .success(let data, _) = try store.load(slot: 1) else {
            return XCTFail("expected the replacing save from load")
        }
        XCTAssertEqual(Array(data), second)
    }

    // MARK: - Reading

    func testReadBytesEqualsLoadData() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        try saveCave(store, slot: 1, payload: (0..<1_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        // 11 bytes: a valid streamed save shorter than the 24-byte header.
        let streamed = makeNRSWBytes(payload: [0xAA, 0xBB, 0xCC])
        try store.save(slot: 2, runBytes: streamed, metadata: streamedMetadata(slot: 2, fileSize: streamed.count))

        for slot in 1...2 {
            guard case .success(let data, let loadedMetadata) = try store.load(slot: slot) else {
                return XCTFail("expected load success for slot \(slot)")
            }
            let payload = try openedPayload(store, slot: slot)
            XCTAssertEqual(payload.slot, slot)
            XCTAssertEqual(payload.metadata, loadedMetadata)
            XCTAssertEqual(try payload.readBytes(), Array(data), "slot \(slot)")
        }
    }

    func testOpenPayloadMatchesLoadErrorOrder() throws {
        for slot in [0, 4, -1] {
            let (store, dir) = makeStore()
            defer { cleanup(dir) }
            XCTAssertThrowsError(try store.load(slot: slot)) { error in
                XCTAssertEqual(describe(error), "invalidSlot(\(slot))")
            }
            XCTAssertThrowsError(try store.openPayload(slot: slot)) { error in
                XCTAssertEqual(describe(error), "invalidSlot(\(slot))")
            }
        }

        let cases: [(name: String, setUp: (SaveStore) throws -> Void, expected: (SaveStore) -> String)] = [
            ("valid cave run", { store in
                _ = try self.saveCave(store, slot: 2, payload: [1, 2, 3])
            }, { _ in "success(fileSize: 27) \(self.caveMetadata(slot: 2, fileSize: 27))" }),
            ("empty slot", { _ in }, { _ in "empty" }),
            ("over the streamed cap", { store in
                try self.makeStreamedSparseSlot(store, slot: 2, fileSize: SaveStore.maximumStreamedDataFileBytes + 1)
            }, { _ in "corrupted(corruptedSave)" }),
            ("between the caps without streamed magic", { store in
                try self.makeCaveSparseSlot(store, slot: 2, fileSize: SaveStore.maximumDataFileBytes + 1)
            }, { _ in "corrupted(corruptedSave)" }),
            ("missing sidecar", { store in
                try self.saveCave(store, slot: 2, payload: [1, 2, 3])
                try FileManager.default.removeItem(at: store.slotMetaURL(2))
            }, { store in "corrupted(missingFile(\(store.slotMetaURL(2).path)))" }),
            ("bad sidecar", { store in
                try self.saveCave(store, slot: 2, payload: [1, 2, 3])
                try Data("not json".utf8).write(to: store.slotMetaURL(2))
            }, { _ in "corrupted(jsonDecodeFailed)" }),
            ("bad header", { store in
                let bytes = try self.saveCave(store, slot: 2, payload: [1, 2, 3])
                try Data(Array("XXXX".utf8) + bytes.dropFirst(4)).write(to: store.slotDataURL(2))
            }, { _ in "corrupted(corruptedSave)" }),
            ("kind mismatch", { store in
                let bytes = self.makeNRSVBytes(payload: [1, 2, 3])
                try FileManager.default.createDirectory(at: store.savesDirectory, withIntermediateDirectories: true)
                try Data(bytes).write(to: store.slotDataURL(2))
                try self.writeSidecar(store, slot: 2, self.streamedMetadata(slot: 2, fileSize: bytes.count))
            }, { _ in "corrupted(corruptedSave)" }),
        ]

        for testCase in cases {
            let (store, dir) = makeStore()
            defer { cleanup(dir) }
            try testCase.setUp(store)
            let loaded = describe(try store.load(slot: 2))
            let opened = describe(try store.openPayload(slot: 2))
            XCTAssertEqual(loaded, testCase.expected(store), testCase.name)
            XCTAssertEqual(opened, loaded, testCase.name)
        }
    }

    func testSecondReadThrowsAlreadyRead() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        let bytes = try saveCave(store, slot: 3, payload: [7, 8, 9])
        let payload = try openedPayload(store, slot: 3)

        XCTAssertEqual(try payload.readBytes(), bytes)
        assertReadFails(payload, with: .alreadyRead)
    }

    func testAppendDuringReadThrowsChangedDuringRead() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        try saveCave(store, slot: 1, payload: [1, 2, 3])
        let payload = try openedPayload(store, slot: 1)

        let handle = try FileHandle(forWritingTo: store.slotDataURL(1))
        try handle.seekToEnd()
        try handle.write(contentsOf: Data([0xEE, 0xEE]))
        try handle.close()

        assertReadFails(payload, with: .changedDuringRead)
    }

    func testExplicitMtimeChangeThrowsChangedDuringRead() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        try saveCave(store, slot: 1, payload: [1, 2, 3])
        let payload = try openedPayload(store, slot: 1)

        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 1_000_000_000)],
            ofItemAtPath: store.slotDataURL(1).path
        )

        assertReadFails(payload, with: .changedDuringRead)
    }

    func testTruncationThrowsChangedDuringRead() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        try saveCave(store, slot: 1, payload: [1, 2, 3, 4, 5, 6])
        let payload = try openedPayload(store, slot: 1)

        let handle = try FileHandle(forWritingTo: store.slotDataURL(1))
        try handle.truncate(atOffset: 10)
        try handle.close()

        assertReadFails(payload, with: .changedDuringRead)
    }

    func testPayloadClosesAfterReadAndOnFailure() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        try saveCave(store, slot: 1, payload: [1, 2, 3])
        try saveCave(store, slot: 2, payload: [4, 5, 6])

        let read = try openedPayload(store, slot: 1)
        let readDescriptor = read.fileDescriptor
        XCTAssertTrue(read.isOpen)
        XCTAssertNotEqual(fcntl(readDescriptor, F_GETFD), -1)
        _ = try read.readBytes()
        XCTAssertFalse(read.isOpen)
        XCTAssertEqual(read.fileDescriptor, -1)
        XCTAssertEqual(fcntl(readDescriptor, F_GETFD), -1)

        let failed = try openedPayload(store, slot: 2)
        let failedDescriptor = failed.fileDescriptor
        XCTAssertTrue(failed.isOpen)
        let handle = try FileHandle(forWritingTo: store.slotDataURL(2))
        try handle.truncate(atOffset: 4)
        try handle.close()
        assertReadFails(failed, with: .changedDuringRead)
        XCTAssertFalse(failed.isOpen)
        XCTAssertEqual(fcntl(failedDescriptor, F_GETFD), -1)
    }

    // MARK: - Data-read observer

    func testObserverCalledOncePerPayloadRead() throws {
        let recorder = ReadRecorder()
        let (store, dir) = makeStore(dataReadObserver: recorder.observer)
        defer { cleanup(dir) }
        try saveCave(store, slot: 1, payload: [1, 2, 3])
        try saveCave(store, slot: 2, payload: [4, 5, 6])

        let first = try openedPayload(store, slot: 2)
        let second = try openedPayload(store, slot: 1)
        XCTAssertEqual(recorder.slots, [], "opening reads no whole file")

        _ = try first.readBytes()
        XCTAssertEqual(recorder.slots, [2])
        assertReadFails(first, with: .alreadyRead)
        XCTAssertEqual(recorder.slots, [2], "a refused second read reads nothing")
        _ = try second.readBytes()
        XCTAssertEqual(recorder.slots, [2, 1])
    }

    func testLoadCallsObserverBeforeFullRead() throws {
        let recorder = ReadRecorder()
        let (store, dir) = makeStore(dataReadObserver: recorder.observer)
        defer { cleanup(dir) }
        try saveCave(store, slot: 1, payload: [1, 2, 3])
        try makeStreamedSparseSlot(store, slot: 3, fileSize: SaveStore.maximumStreamedDataFileBytes + 1)

        // Rewriting the payload from inside the observer shows in the loaded
        // bytes only if the observer runs before the whole file is read.
        let rewritten = makeNRSVBytes(payload: [0xA1, 0xA2, 0xA3])
        let dataPath = store.slotDataURL(1).path
        recorder.setOnRead { _ in
            _ = FileManager.default.createFile(atPath: dataPath, contents: Data(rewritten))
        }

        guard case .success(let data, _) = try store.load(slot: 1) else {
            return XCTFail("expected load success")
        }
        XCTAssertEqual(Array(data), rewritten)
        XCTAssertEqual(recorder.slots, [1])

        guard case .empty = try store.load(slot: 2) else {
            return XCTFail("expected an empty slot 2")
        }
        guard case .corrupted(.corruptedSave) = try store.load(slot: 3) else {
            return XCTFail("expected an over-cap slot 3")
        }
        XCTAssertEqual(recorder.slots, [1], "no whole read for an empty or over-cap slot")
    }

    // MARK: - File identity

    func testSlotFileIdentityNilForEmptySlot() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        for slot in [0, 1, 2, 3, 4] {
            XCTAssertNil(store.slotFileIdentity(slot: slot), "slot \(slot) before any save")
        }

        try saveCave(store, slot: 1, payload: [1, 2, 3])
        XCTAssertNotNil(store.slotFileIdentity(slot: 1))
        XCTAssertNil(store.slotFileIdentity(slot: 2))
        XCTAssertNil(store.slotFileIdentity(slot: 0))
        XCTAssertNil(store.slotFileIdentity(slot: 4))
    }

    func testIdentityChangesOnSaveAndStaysOnRestat() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        let bytes = try saveCave(store, slot: 2, payload: [1, 2, 3])

        let first = try XCTUnwrap(store.slotFileIdentity(slot: 2))
        let again = try XCTUnwrap(store.slotFileIdentity(slot: 2))
        XCTAssertEqual(first, again)
        XCTAssertEqual(first.markKey, again.markKey)
        XCTAssertEqual(first.markKey.count, 48)
        XCTAssertEqual(first.size, bytes.count)
        XCTAssertEqual(try openedPayload(store, slot: 2).identity, first)

        try saveCave(store, slot: 2, payload: [1, 2, 3])
        let replaced = try XCTUnwrap(store.slotFileIdentity(slot: 2))
        XCTAssertNotEqual(replaced, first)
        XCTAssertNotEqual(replaced.markKey, first.markKey)
        XCTAssertEqual(replaced.size, first.size)
    }

    // MARK: - Unreadable files

    func testUnreadableSlotOpenErrors() throws {
        try XCTSkipIf(geteuid() == 0, "root ignores permissions")
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        try saveCave(store, slot: 1, payload: [1, 2, 3])
        try makeCaveSparseSlot(store, slot: 2, fileSize: SaveStore.maximumDataFileBytes + 1)
        let paths = [store.slotDataURL(1).path, store.slotDataURL(2).path]
        for path in paths {
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: path)
        }
        defer {
            for path in paths {
                try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path)
            }
        }

        XCTAssertEqual(describe(try store.openPayload(slot: 1)), "corrupted(readFailed)")
        XCTAssertEqual(describe(try store.load(slot: 1)), "corrupted(readFailed)")
        XCTAssertEqual(describe(try store.openPayload(slot: 2)), "corrupted(corruptedSave)")
        XCTAssertEqual(describe(try store.load(slot: 2)), "corrupted(corruptedSave)")
    }

    // MARK: - Helpers

    /// An NRSW header (magic, format version 1, terrain version 0), then `payload`.
    private func makeNRSWBytes(payload: [UInt8]) -> [UInt8] {
        [0x4E, 0x52, 0x53, 0x57, 1, 0, 0, 0] + payload
    }

    private func streamedMetadata(slot: Int, fileSize: Int) -> SaveSlotMetadata {
        SaveSlotMetadata(
            slotIndex: slot, seed: 9, level: 0, biomeName: "depths",
            depthY: 2_048, runGold: 0, playTimeTicks: 900,
            saveDate: Date(timeIntervalSince1970: 1_700_000_000), formatVersion: 1, fileSize: fileSize,
            runKind: .streamed
        )
    }

    private func writeSidecar(_ store: SaveStore, slot: Int, _ metadata: SaveSlotMetadata) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(metadata).write(to: store.slotMetaURL(slot), options: .atomic)
    }

    /// Writes slot `slot` as a sparse file of exactly `fileSize` bytes starting
    /// with `header`, with `metadata` as its sidecar.
    private func writeSparseSlot(
        _ store: SaveStore, slot: Int, header: [UInt8], fileSize: UInt64, metadata: SaveSlotMetadata
    ) throws {
        try FileManager.default.createDirectory(at: store.savesDirectory, withIntermediateDirectories: true)
        try Data(header).write(to: store.slotDataURL(slot), options: .atomic)
        let handle = try FileHandle(forWritingTo: store.slotDataURL(slot))
        try handle.truncate(atOffset: fileSize)
        try handle.close()
        try writeSidecar(store, slot: slot, metadata)
    }

    /// A sparse Cave Run whose header and sidecar both declare `fileSize`.
    private func makeCaveSparseSlot(_ store: SaveStore, slot: Int, fileSize: UInt64) throws {
        var header = makeNRSVBytes(payload: [])
        let declaredPayload = UInt32(fileSize - UInt64(SaveStore.headerSize))
        header[12] = UInt8(declaredPayload & 0xFF)
        header[13] = UInt8((declaredPayload >> 8) & 0xFF)
        header[14] = UInt8((declaredPayload >> 16) & 0xFF)
        header[15] = UInt8((declaredPayload >> 24) & 0xFF)
        try writeSparseSlot(
            store, slot: slot, header: header, fileSize: fileSize,
            metadata: caveMetadata(slot: slot, fileSize: Int(fileSize))
        )
    }

    /// A sparse streamed run (NRSW header, then zeros) with a sidecar declaring `fileSize`.
    private func makeStreamedSparseSlot(_ store: SaveStore, slot: Int, fileSize: UInt64) throws {
        try writeSparseSlot(
            store, slot: slot, header: makeNRSWBytes(payload: []), fileSize: fileSize,
            metadata: streamedMetadata(slot: slot, fileSize: Int(fileSize))
        )
    }

    private func assertReadFails(
        _ payload: SlotPayload, with expected: SlotPayloadReadError,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertThrowsError(try payload.readBytes(), file: file, line: line) { error in
            guard case .readFailed(let inner) = error as? SaveStoreError else {
                return XCTFail("expected readFailed, got \(error)", file: file, line: line)
            }
            XCTAssertEqual(inner as? SlotPayloadReadError, expected, file: file, line: line)
        }
    }

    private func describe(_ error: Error) -> String {
        guard let error = error as? SaveStoreError else { return "other(\(error))" }
        switch error {
        case .invalidSlot(let slot): return "invalidSlot(\(slot))"
        case .writeFailed: return "writeFailed"
        case .readFailed: return "readFailed"
        case .jsonEncodeFailed: return "jsonEncodeFailed"
        case .jsonDecodeFailed: return "jsonDecodeFailed"
        case .missingFile(let path): return "missingFile(\(path))"
        case .corruptedSave: return "corruptedSave"
        case .oversizedData(let count): return "oversizedData(\(count))"
        }
    }

    private func describe(_ result: LoadResult) -> String {
        switch result {
        case .success(let data, let metadata): return "success(fileSize: \(data.count)) \(metadata)"
        case .empty: return "empty"
        case .corrupted(let error): return "corrupted(\(describe(error)))"
        }
    }

    private func describe(_ opening: SlotPayloadOpening) -> String {
        switch opening {
        case .opened(let payload): return "success(fileSize: \(payload.identity.size)) \(payload.metadata)"
        case .empty: return "empty"
        case .corrupted(let error): return "corrupted(\(describe(error)))"
        }
    }
}

/// Records, under a lock, each slot the store reports a whole-file read of,
/// and runs an optional action on each.
private final class ReadRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [Int] = []
    private var onRead: (@Sendable (Int) -> Void)?

    var slots: [Int] {
        lock.withLock { recorded }
    }

    func setOnRead(_ action: @escaping @Sendable (Int) -> Void) {
        lock.withLock { onRead = action }
    }

    var observer: SlotDataReadObserver {
        { [self] slot in
            let action = lock.withLock { () -> (@Sendable (Int) -> Void)? in
                recorded.append(slot)
                return onRead
            }
            action?(slot)
        }
    }
}
