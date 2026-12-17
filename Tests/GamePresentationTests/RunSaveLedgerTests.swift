import XCTest
import GamePersistence
@testable import GamePresentation

/// The slots a run is known to occupy and the one-time close at death.
final class RunSaveLedgerTests: XCTestCase {

    func testFreshLedgerIsEmptyAndOpen() {
        let identity = UUID()
        let ledger = RunSaveLedger(identity: identity)
        XCTAssertEqual(ledger.identity, identity)
        XCTAssertTrue(ledger.knownSlots.isEmpty)
        XCTAssertFalse(ledger.isClosed)
        XCTAssertNil(RunSaveLedger(identity: nil).identity)
    }

    func testLoadAndSaveAreRecordedAsASet() {
        var ledger = RunSaveLedger(identity: UUID())
        ledger.recordLoaded(slot: 2)
        ledger.recordSaved(slot: 2)
        ledger.recordSaved(slot: 3)
        XCTAssertEqual(ledger.knownSlots, [2, 3])
    }

    func testOutOfRangeSlotsAreIgnored() {
        var ledger = RunSaveLedger(identity: UUID())
        for slot in [0, -1, Int.min, SaveStore.slotCount + 1, Int.max] {
            ledger.recordLoaded(slot: slot)
            ledger.recordSaved(slot: slot)
        }
        XCTAssertTrue(ledger.knownSlots.isEmpty)
        ledger.recordSaved(slot: 1)
        ledger.recordLoaded(slot: SaveStore.slotCount)
        XCTAssertEqual(ledger.knownSlots, [1, SaveStore.slotCount])
    }

    func testNothingIsRecordedAfterClosing() throws {
        var ledger = RunSaveLedger(identity: UUID())
        ledger.recordSaved(slot: 1)
        _ = try XCTUnwrap(ledger.closeForDeath())
        ledger.recordLoaded(slot: 2)
        ledger.recordSaved(slot: 3)
        XCTAssertEqual(ledger.knownSlots, [1])
        XCTAssertTrue(ledger.isClosed)
    }

    func testCloseForDeathReturnsThePreCloseCopyOnce() throws {
        let identity = UUID()
        var ledger = RunSaveLedger(identity: identity)
        ledger.recordLoaded(slot: 1)
        ledger.recordSaved(slot: 3)

        let copy = try XCTUnwrap(ledger.closeForDeath())
        XCTAssertFalse(copy.isClosed)
        XCTAssertEqual(copy.knownSlots, [1, 3])
        XCTAssertEqual(copy.identity, identity)
        XCTAssertTrue(ledger.isClosed)
        XCTAssertEqual(ledger.knownSlots, [1, 3])

        XCTAssertNil(ledger.closeForDeath())
        XCTAssertTrue(ledger.isClosed)
    }
}
