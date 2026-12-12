import XCTest
import GamePersistence
@testable import GamePresentation
@testable import SimulationCore

/// Which load failures count as damaged content (`RunLoadFailureKind`) and how
/// the in-memory marks overlay the slot statuses (`CorruptedSlotMarks`).
final class CorruptedSlotMarksTests: XCTestCase {

    private struct OtherError: Error {}

    private let failed = Data([1, 2, 3])
    private let rewritten = Data([4, 5, 6])

    private func occupied(slot: Int) -> SaveSlotStatus {
        .occupied(SaveSlotMetadata(
            slotIndex: slot, seed: 7, level: 1, biomeName: "Cave", depthY: 0, runGold: 0,
            playTimeTicks: 0, saveDate: Date(timeIntervalSince1970: 0), formatVersion: 5, fileSize: 3
        ))
    }

    /// Marks over slot 1 holding `failed`.
    private func marksOnSlot1() -> CorruptedSlotMarks {
        var marks = CorruptedSlotMarks()
        XCTAssertTrue(marks.markFailedLoad(slot: 1, loadedContent: failed, currentContent: failed))
        return marks
    }

    // MARK: - Classification

    func testUndecodableContentIsDamaged() {
        let errors: [SaveError] = [
            .truncatedInput(neededBytes: 24, availableBytes: 3),
            .badMagic,
            .digestMismatch(stored: 1, recomputed: 2),
            .worldMetadataMismatch,
            .malformedChunk,
            .invalidGameplayField(.health),
            .oversizedCount(field: .chunks, declared: 2, limit: 1),
            .invalidPickup(id: 1, field: .position),
            .duplicatePickupIds(ids: [1]),
        ]
        for error in errors {
            XCTAssertEqual(RunLoadFailureKind(error), .damagedContent, "\(error)")
        }
    }

    func testVersionRefusalsAndOtherErrorsAreNotContent() {
        let errors: [any Error] = [
            SaveError.unknownFormatVersion(99),
            SaveError.unsupportedRulesVersion(99),
            SaveError.unsupportedDigestVersion(99),
            SaveError.unsupportedFlags(1),
            SaveError.sanctuaryActive,
            SaveError.creatureKindUnknown("newer"),
            SaveError.biomeHazardKindUnknown("newer"),
            SaveError.invalidBlueprintId("newer"),
            SaveError.unknownMaterial(17),
            SaveStoreError.corruptedSave,
            RunSaveRefusal.noActiveRun,
            SimulationError.tickOverflow,
            CocoaError(.fileReadUnknown),
            OtherError(),
        ]
        for error in errors {
            XCTAssertEqual(RunLoadFailureKind(error), .notContent, "\(error)")
        }
    }

    // MARK: - Marks

    func testMarksOnlyWhenTheSlotStillHoldsTheFailedContent() {
        var marks = CorruptedSlotMarks()
        XCTAssertFalse(marks.markFailedLoad(slot: 1, loadedContent: failed, currentContent: nil))
        XCTAssertFalse(marks.markFailedLoad(slot: 1, loadedContent: failed, currentContent: rewritten))
        XCTAssertFalse(marks.isMarked(slot: 1))
        XCTAssertEqual(marks, CorruptedSlotMarks())
        XCTAssertTrue(marks.markFailedLoad(slot: 1, loadedContent: failed, currentContent: failed))
        XCTAssertTrue(marks.isMarked(slot: 1))
        XCTAssertFalse(marks.isMarked(slot: 2))
    }

    func testClearDropsTheMarkRegardlessOfContent() {
        var marks = marksOnSlot1()
        marks.clear(slot: 2)
        XCTAssertTrue(marks.isMarked(slot: 1))
        marks.clear(slot: 1)
        XCTAssertFalse(marks.isMarked(slot: 1))
    }

    func testMatchesNeedsAMarkAndEqualContent() {
        let marks = marksOnSlot1()
        XCTAssertTrue(marks.matches(slot: 1, currentContent: failed))
        XCTAssertFalse(marks.matches(slot: 1, currentContent: rewritten))
        XCTAssertFalse(marks.matches(slot: 1, currentContent: nil))
        XCTAssertFalse(marks.matches(slot: 2, currentContent: failed))
        XCTAssertFalse(marks.matches(slot: 2, currentContent: nil))
    }

    // MARK: - Apply

    func testApplyShowsAMarkedSlotAsCorruptedEveryTime() {
        var marks = marksOnSlot1()
        let disk = [occupied(slot: 1), occupied(slot: 2), .empty]
        var reads: [Int] = []
        for _ in 0..<2 {
            let shown = marks.apply(to: disk) { slot in
                reads.append(slot)
                return failed
            }
            XCTAssertEqual(shown, [.corrupted, occupied(slot: 2), .empty])
        }
        XCTAssertEqual(reads, [1, 1], "only the marked slot is read")
        XCTAssertTrue(marks.isMarked(slot: 1))
    }

    func testApplyDropsTheMarkWhenContentChangedOrCannotBeRead() {
        for current in [rewritten, nil] {
            var marks = marksOnSlot1()
            let disk = [occupied(slot: 1), .empty, .empty]
            XCTAssertEqual(marks.apply(to: disk) { _ in current }, disk)
            XCTAssertFalse(marks.isMarked(slot: 1))
            XCTAssertEqual(marks.apply(to: disk) { _ in failed }, disk, "a dropped mark does not return")
        }
    }

    func testApplyDropsTheMarkForAnEmptyOrCorruptedSlotWithoutReadingIt() {
        for status in [SaveSlotStatus.empty, .corrupted] {
            var marks = marksOnSlot1()
            var reads = 0
            let disk = [status, .empty, .empty]
            let shown = marks.apply(to: disk) { _ in
                reads += 1
                return failed
            }
            XCTAssertEqual(shown, disk)
            XCTAssertEqual(reads, 0)
            XCTAssertFalse(marks.isMarked(slot: 1))
        }
    }

    func testApplyWithoutMarksReadsNothing() {
        var marks = CorruptedSlotMarks()
        var reads = 0
        let disk = [occupied(slot: 1), .corrupted, .empty]
        let shown = marks.apply(to: disk) { _ in
            reads += 1
            return failed
        }
        XCTAssertEqual(shown, disk)
        XCTAssertEqual(reads, 0)
    }
}
