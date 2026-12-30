import WorldTestSupport
import XCTest
import GamePersistence
@testable import GamePresentation
@testable import SimulationCore

/// Which slots a death deletes (pure selection) and their removal from a store.
final class RunSaveDeletionTests: XCTestCase {

    private let runX = UUID()
    private let runY = UUID()

    private func occupied(_ slot: Int, identity: UUID?) -> SaveSlotStatus {
        .occupied(SaveSlotMetadata(
            slotIndex: slot, seed: 1, level: 1, biomeName: "Cave", depthY: 0, runGold: 0,
            playTimeTicks: 0, saveDate: Date(timeIntervalSince1970: 0), formatVersion: 1, fileSize: 1,
            runIdentity: identity
        ))
    }

    // MARK: - Selection

    func testIdentityMatchesAreDeletedAscending() {
        let statuses: [SaveSlotStatus] = [
            occupied(1, identity: runX), occupied(2, identity: runY), occupied(3, identity: runX)
        ]
        XCTAssertEqual(
            RunSaveDeletion.slotsToDelete(identity: runX, knownSlots: [], statuses: statuses), [1, 3]
        )
    }

    func testIdentityMatchNeedsNoKnownSlot() {
        let statuses: [SaveSlotStatus] = [.empty, occupied(2, identity: runX), .empty]
        XCTAssertEqual(
            RunSaveDeletion.slotsToDelete(identity: runX, knownSlots: [1, 3], statuses: statuses), [2]
        )
    }

    func testNilIdentityNeverMatchesNilIdentity() {
        let statuses: [SaveSlotStatus] = [occupied(1, identity: nil), occupied(2, identity: nil), .empty]
        XCTAssertEqual(RunSaveDeletion.slotsToDelete(identity: nil, knownSlots: [], statuses: statuses), [])
    }

    func testLoadedNilIdentitySlotIsTheOnlyOneDeleted() {
        let statuses: [SaveSlotStatus] = [occupied(1, identity: nil), occupied(2, identity: nil), .empty]
        XCTAssertEqual(RunSaveDeletion.slotsToDelete(identity: nil, knownSlots: [1], statuses: statuses), [1])
    }

    func testNilIdentityDeletesOnlyTheKnownSlot() {
        let statuses: [SaveSlotStatus] = [occupied(1, identity: nil), occupied(2, identity: nil), .empty]
        XCTAssertEqual(RunSaveDeletion.slotsToDelete(identity: nil, knownSlots: [2], statuses: statuses), [2])
    }

    func testNilIdentityKeepsAKnownSlotThatNowHoldsAnotherRun() {
        let statuses: [SaveSlotStatus] = [occupied(1, identity: runY), .empty, .empty]
        XCTAssertEqual(RunSaveDeletion.slotsToDelete(identity: nil, knownSlots: [1], statuses: statuses), [])
    }

    func testKnownSlotHoldingAnotherIdentityIsKept() {
        let statuses: [SaveSlotStatus] = [occupied(1, identity: runY), occupied(2, identity: runX), .empty]
        XCTAssertEqual(
            RunSaveDeletion.slotsToDelete(identity: runX, knownSlots: [1, 2], statuses: statuses), [2]
        )
    }

    func testKnownCorruptedSlotIsDeletedAndUnknownIsKept() {
        let statuses: [SaveSlotStatus] = [.corrupted, .corrupted, occupied(3, identity: runX)]
        XCTAssertEqual(
            RunSaveDeletion.slotsToDelete(identity: runX, knownSlots: [2], statuses: statuses), [2, 3]
        )
        XCTAssertEqual(
            RunSaveDeletion.slotsToDelete(identity: nil, knownSlots: [2], statuses: statuses), [2]
        )
        XCTAssertEqual(
            RunSaveDeletion.slotsToDelete(identity: runX, knownSlots: [], statuses: statuses), [3]
        )
    }

    func testStatusesBeyondTheSlotCountAreIgnored() {
        let statuses: [SaveSlotStatus] = [
            occupied(1, identity: runX), occupied(2, identity: runX), occupied(3, identity: runX),
            occupied(4, identity: runX), occupied(5, identity: runX)
        ]
        let slots = RunSaveDeletion.slotsToDelete(identity: runX, knownSlots: [4, 5], statuses: statuses)
        XCTAssertEqual(slots, [1, 2, 3])
        XCTAssertTrue(slots.allSatisfy { (1...SaveStore.slotCount).contains($0) })
    }

    func testKnownSlotHoldingNoIdentityIsKeptForARunWithAnIdentity() {
        let statuses: [SaveSlotStatus] = [occupied(1, identity: nil), occupied(2, identity: runX), .empty]
        XCTAssertEqual(
            RunSaveDeletion.slotsToDelete(identity: runX, knownSlots: [1, 2], statuses: statuses), [2]
        )
    }

    func testStreamedRunDeletesBothSlotsItRecordedAndNothingElse() throws {
        var ledger = RunSaveLedger(identity: nil)
        ledger.recordSaved(slot: 1)
        ledger.recordSaved(slot: 3)
        let statuses: [SaveSlotStatus] = [
            occupied(1, identity: nil), occupied(2, identity: nil), occupied(3, identity: nil)
        ]
        let closed = try XCTUnwrap(ledger.closeForDeath())
        XCTAssertNil(closed.identity)
        XCTAssertEqual(closed.knownSlots, [1, 3])
        XCTAssertEqual(
            RunSaveDeletion.slotsToDelete(
                identity: closed.identity, knownSlots: closed.knownSlots, statuses: statuses
            ),
            [1, 3]
        )
    }

    func testEmptyInputSelectsNothing() {
        XCTAssertEqual(RunSaveDeletion.slotsToDelete(identity: runX, knownSlots: [], statuses: []), [])
        XCTAssertEqual(RunSaveDeletion.slotsToDelete(identity: nil, knownSlots: [1, 2, 3], statuses: []), [])
        XCTAssertEqual(
            RunSaveDeletion.slotsToDelete(identity: runX, knownSlots: [1, 2, 3], statuses: SaveSlotStatus.allEmpty),
            []
        )
    }

    func testOutOfRangeKnownSlotsSelectNothing() {
        let statuses: [SaveSlotStatus] = [.empty, .empty, .empty]
        XCTAssertEqual(
            RunSaveDeletion.slotsToDelete(identity: nil, knownSlots: [0, 4, -1], statuses: statuses), []
        )
    }

    /// Run X saved to slots 1 and 2, an unrelated run Y to slot 3.
    func testDeathOfOneRunKeepsAnotherRunsSlot() {
        let statuses: [SaveSlotStatus] = [
            occupied(1, identity: runX), occupied(2, identity: runX), occupied(3, identity: runY)
        ]
        XCTAssertEqual(
            RunSaveDeletion.slotsToDelete(identity: runX, knownSlots: [1, 2], statuses: statuses), [1, 2]
        )
        XCTAssertEqual(
            RunSaveDeletion.slotsToDelete(identity: runY, knownSlots: [3], statuses: statuses), [3]
        )
    }

    // MARK: - Files

    private func makeStore() throws -> (store: SaveStore, directory: URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx-runsave-\(UUID().uuidString)")
        return (SaveStore(directory: directory), directory)
    }

    private func saveRun(_ store: SaveStore, slot: Int, identity: UUID?) throws {
        let run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let controller = WandController(wand: run.activeWand, manaPool: ManaPool())
        let state = try RunSavePreparation.saveState(run: run, wandController: controller)
        let bytes = try SaveCodec().encodeRun(state)
        var metadata = SaveSlotMetadataExtraction().metadata(
            from: run, slot: slot, date: Date(), fileSize: bytes.count
        )
        metadata.runIdentity = identity
        try store.save(slot: slot, runBytes: bytes, metadata: metadata)
    }

    private func files(_ directory: URL) -> Set<String> {
        Set((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
    }

    func testDeleteSlotsRemovesDataAndMetaFiles() throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        try saveRun(store, slot: 1, identity: runX)
        try saveRun(store, slot: 2, identity: runX)
        try saveRun(store, slot: 3, identity: runY)
        let before = files(directory)
        XCTAssertEqual(before.count, 6)

        let slots = RunSaveDeletion.slotsToDelete(
            identity: runX, knownSlots: [1, 2], statuses: store.slotStatuses()
        )
        XCTAssertEqual(slots, [1, 2])
        XCTAssertEqual(RunSaveDeletion.deleteSlots(slots, in: store), [])

        XCTAssertEqual(files(directory).count, 2)
        XCTAssertEqual(store.slotStatuses()[0], .empty)
        XCTAssertEqual(store.slotStatuses()[1], .empty)
        XCTAssertEqual(store.slotStatuses()[2].metadata?.runIdentity, runY)
    }

    /// With the directory read-only, removing a file throws `.writeFailed`;
    /// every slot is still attempted and reported in order.
    func testDeleteSlotsContinuesPastFailures() throws {
        try XCTSkipIf(geteuid() == 0, "root ignores directory permissions")
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        try saveRun(store, slot: 1, identity: runX)
        try saveRun(store, slot: 2, identity: runX)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
        }

        let failures = RunSaveDeletion.deleteSlots([1, 2], in: store)
        XCTAssertEqual(failures.map(\.slot), [1, 2])
        XCTAssertEqual(failures.first?.message, "Slot 1: could not delete the save")
        XCTAssertEqual(failures.last?.message, "Slot 2: could not delete the save")
    }

    func testDeleteSlotsReportsOnlyTheSlotThatFailed() throws {
        try XCTSkipIf(geteuid() == 0, "root ignores directory permissions")
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        try saveRun(store, slot: 1, identity: runX)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
        }

        let failures = RunSaveDeletion.deleteSlots([1, 2, 3], in: store)
        XCTAssertEqual(failures, [RunSaveDeletionFailure(slot: 1, message: "Slot 1: could not delete the save")])
    }

    // MARK: - Only a closed ledger deletes

    func testDeathFlowDeletesExactlyTheRunsSlots() throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        try saveRun(store, slot: 1, identity: runX)
        try saveRun(store, slot: 2, identity: runY)
        var ledger = RunSaveLedger(identity: runX)
        ledger.recordLoaded(slot: 1)

        let closed = try XCTUnwrap(ledger.closeForDeath())
        let slots = RunSaveDeletion.slotsToDelete(
            identity: closed.identity, knownSlots: closed.knownSlots, statuses: store.slotStatuses()
        )
        XCTAssertEqual(RunSaveDeletion.deleteSlots(slots, in: store), [])
        XCTAssertEqual(store.slotStatuses()[0], .empty)
        XCTAssertEqual(store.slotStatuses()[1].metadata?.runIdentity, runY)
        XCTAssertNil(ledger.closeForDeath())
    }
}
