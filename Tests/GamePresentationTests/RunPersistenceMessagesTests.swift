import XCTest
import GamePersistence
@testable import GamePresentation
@testable import SimulationCore

/// The status-line text of a failed load, save or delete.
final class RunPersistenceMessagesTests: XCTestCase {

    private struct Underlying: Error {}
    private let slot = 2
    private let chunk = ChunkPosition(x: 1, y: 2)

    /// One value of every `SaveError` case. The switch in `testSampleCoversEveryCase`
    /// has no `default`, so a new case does not compile until it is listed here.
    private var allSaveErrors: [SaveError] {
        [
            .truncatedInput(neededBytes: 24, availableBytes: 3), .badMagic, .unknownFormatVersion(99),
            .unsupportedRulesVersion(99), .unsupportedDigestVersion(99), .unsupportedFlags(1),
            .payloadSizeMismatch(declaredBytes: 2, actualBytes: 1),
            .oversizedPayload(declaredBytes: 2, limitBytes: 1),
            .oversizedCount(field: .chunks, declared: 2, limit: 1),
            .chunkCountMismatch(declared: 2, decoded: 1), .duplicateChunk(chunk),
            .nonCanonicalChunkOrder(chunk), .nonCanonicalCommandOrder(previousTick: 2, nextTick: 1),
            .outOfRangeChunk(chunk), .outOfRangeCell(CellPosition(x: 1, y: 2)), .unknownMaterial(250),
            .invalidCellEntry(chunk: chunk, localIndex: 1), .invalidMotionState(chunk: chunk, localIndex: 1),
            .commandTickNotInFuture(tick: 1, completedTick: 2), .invalidCommandFlag(9),
            .invalidGameplayField(.health), .digestMismatch(stored: 1, recomputed: 2),
            .invalidChunkFlow(chunk), .unsupportedWandCount(9), .invalidBlueprintId("x"), .worldMetadataMismatch,
            .creatureKindUnknown("x"), .biomeHazardKindUnknown("x"), .malformedChunk,
            .wandCountOutOfRange(count: 9, min: 1, max: 2), .levelOutOfRange(level: 0, min: 1),
            .worldHeightOutOfRange(height: 1, min: 2, max: 3), .worldWidthOutOfRange(width: 1, min: 2, max: 3),
            .worldDimensionProductOutOfRange(product: 9, max: 1), .duplicateCreatureIds(ids: [1]),
            .flaskCountOutOfRange(count: 9, min: 1, max: 2), .flaskEntryCountOutOfRange(count: 9, min: 1, max: 2),
            .flaskTotalCountOutOfRange(total: 9, capacity: 1),
            .wandNextSlotIndexOutOfRange(index: 9, capacity: 1),
            .wandActiveSlotIndexOutOfRange(index: 9, capacity: 1),
            .biomeHazardSizeOutOfRange(size: 9, min: 1, max: 2),
            .excessiveEmptyChunks(declared: 9, payloadBytes: 1),
            .invalidPickup(id: 1, field: .position), .duplicatePickupIds(ids: [1]), .invalidDebris(id: 1),
            .payloadChecksumMismatch(stored: 1, recomputed: 2),
        ]
    }

    private var allStoreErrors: [SaveStoreError] {
        [
            .invalidSlot(9), .writeFailed(Underlying()), .readFailed(Underlying()),
            .jsonEncodeFailed(Underlying()), .jsonDecodeFailed(Underlying()), .missingFile("slot_1.nrsv"),
            .corruptedSave, .oversizedData(300_000_000),
        ]
    }

    /// One value of every `StreamedRunSaveError` case with its expected
    /// category. The switch in `testStreamedSampleCoversEveryCase` has no
    /// `default`, so a new case does not compile until it is listed here.
    private var allStreamedErrors: [(error: StreamedRunSaveError, category: StreamedSaveErrorCategory)] {
        [
            (.truncated(.store), .damagedBytes), (.badMagic, .damagedBytes),
            (.unknownFormatVersion(6), .otherGameVersion), (.terrainVersionMismatch(9), .otherGameVersion),
            (.oversizedInput(300_000_000), .damagedBytes), (.trailingBytes(3), .damagedBytes),
            (.invalidStart, .damagedBytes), (.focusOutsideWorld, .damagedBytes), (.focusMismatch, .damagedBytes),
            (.simulatedRegionNotResident(chunk), .damagedBytes), (.characterOutOfBounds, .damagedBytes),
            (.invalidCharacterField(.id), .damagedBytes), (.invalidVitals(.health), .damagedBytes),
            (.missingWand, .damagedBytes), (.invalidWand(.capacity), .damagedBytes),
            (.invalidWand(.manaCurrent), .damagedBytes), (.unknownBlueprintId("x"), .otherGameVersion),
            (.commandCountAboveLimit(70_000), .pendingWork),
            (.invalidCommand, .damagedBytes), (.commandNotResident(CellPosition(x: 1, y: 2)), .damagedBytes),
            (.paintStrokeCountAboveLimit(70_000), .pendingWork), (.brushCostAboveLimit(3_000_000), .pendingWork),
            (.invalidBrush, .pendingWork), (.chunkOutsideWorld(chunk), .damagedBytes),
            (.duplicateChunk(chunk), .damagedBytes), (.nonCanonicalChunkOrder(chunk), .damagedBytes),
            (.residentAboveCeiling, .damagedBytes), (.storeBoundMismatch(9), .damagedBytes),
            (.storedCountAboveBound(9), .damagedBytes), (.invalidRevertedCount, .damagedBytes),
            (.unknownMaterial(250), .otherGameVersion), (.invalidThermalState(chunk), .damagedBytes),
            (.invalidMotionState(chunk), .damagedBytes), (.malformedChunk(chunk), .damagedBytes),
            (.invalidChunkFlow(chunk), .damagedBytes), (.invalidDebris(id: 1), .damagedBytes),
            (.invalidGold(.total), .damagedBytes), (.invalidKilledSpawns(.count), .damagedBytes),
            (.restoreFailed("x"), .damagedBytes),
        ]
    }

    private var allRefusals: [RunSaveRefusal] { [.hardcore, .noActiveRun, .died] }

    private var everyError: [any Error] {
        allSaveErrors + allStoreErrors + allRefusals + allStreamedErrors.map(\.error)
            + [NSError(domain: "Unrelated", code: 19, userInfo: [NSLocalizedDescriptionKey: "The operation couldn\u{2019}t be completed. (x error 19.)"])]
    }

    private func message(_ operation: RunPersistenceOperation, _ error: any Error) -> String {
        RunPersistenceMessages.message(operation: operation, slot: slot, error: error)
    }

    func testSampleCoversEveryCase() {
        for error in allSaveErrors {
            switch error {
            case .truncatedInput, .badMagic, .unknownFormatVersion, .unsupportedRulesVersion,
                 .unsupportedDigestVersion, .unsupportedFlags, .payloadSizeMismatch, .oversizedPayload,
                 .oversizedCount, .chunkCountMismatch, .duplicateChunk, .nonCanonicalChunkOrder,
                 .nonCanonicalCommandOrder, .outOfRangeChunk, .outOfRangeCell, .unknownMaterial,
                 .invalidCellEntry, .invalidMotionState, .commandTickNotInFuture, .invalidCommandFlag,
                 .invalidGameplayField, .digestMismatch, .invalidChunkFlow, .unsupportedWandCount,
                 .invalidBlueprintId, .worldMetadataMismatch, .creatureKindUnknown, .biomeHazardKindUnknown,
                 .malformedChunk, .wandCountOutOfRange, .levelOutOfRange, .worldHeightOutOfRange,
                 .worldWidthOutOfRange, .worldDimensionProductOutOfRange, .duplicateCreatureIds,
                 .flaskCountOutOfRange, .flaskEntryCountOutOfRange, .flaskTotalCountOutOfRange,
                 .wandNextSlotIndexOutOfRange, .wandActiveSlotIndexOutOfRange, .biomeHazardSizeOutOfRange,
                 .excessiveEmptyChunks, .invalidPickup, .duplicatePickupIds, .invalidDebris,
                 .payloadChecksumMismatch:
                break
            }
        }
        for error in allStoreErrors {
            switch error {
            case .invalidSlot, .writeFailed, .readFailed, .jsonEncodeFailed, .jsonDecodeFailed,
                 .missingFile, .corruptedSave, .oversizedData:
                break
            }
        }
    }

    func testStreamedSampleCoversEveryCase() {
        for (error, _) in allStreamedErrors {
            switch error {
            case .truncated, .badMagic, .unknownFormatVersion, .terrainVersionMismatch, .oversizedInput,
                 .trailingBytes, .invalidStart, .focusOutsideWorld, .focusMismatch, .simulatedRegionNotResident,
                 .characterOutOfBounds, .invalidCharacterField, .invalidVitals, .missingWand, .invalidWand,
                 .unknownBlueprintId, .commandCountAboveLimit, .invalidCommand,
                 .commandNotResident, .paintStrokeCountAboveLimit, .brushCostAboveLimit, .invalidBrush,
                 .chunkOutsideWorld, .duplicateChunk, .nonCanonicalChunkOrder, .residentAboveCeiling,
                 .storeBoundMismatch, .storedCountAboveBound, .invalidRevertedCount, .unknownMaterial,
                 .invalidThermalState, .invalidMotionState, .malformedChunk, .invalidChunkFlow, .invalidDebris,
                 .invalidGold, .invalidKilledSpawns, .restoreFailed:
                break
            }
        }
    }

    func testStreamedErrorCategories() {
        for (error, category) in allStreamedErrors {
            XCTAssertEqual(error.persistenceCategory, category, "\(error)")
        }
    }

    func testStreamedLoadGrouping() {
        let otherVersion = "Slot 2: save is from another game version"
        let damaged = "Slot 2: save is damaged"
        XCTAssertEqual(message(.load, StreamedRunSaveError.terrainVersionMismatch(9)), otherVersion)
        XCTAssertEqual(RunLoadFailureKind(StreamedRunSaveError.terrainVersionMismatch(9)), .notContent)
        XCTAssertEqual(message(.load, StreamedRunSaveError.unknownFormatVersion(6)), otherVersion)
        XCTAssertEqual(RunLoadFailureKind(StreamedRunSaveError.unknownFormatVersion(6)), .notContent)
        XCTAssertEqual(message(.load, StreamedRunSaveError.invalidStart), damaged)
        XCTAssertEqual(RunLoadFailureKind(StreamedRunSaveError.invalidStart), .damagedContent)
        for (error, category) in allStreamedErrors {
            let expectedText = category == .otherGameVersion ? otherVersion : damaged
            let expectedKind: RunLoadFailureKind = category == .otherGameVersion ? .notContent : .damagedContent
            XCTAssertEqual(message(.load, error), expectedText, "\(error)")
            XCTAssertEqual(RunLoadFailureKind(error), expectedKind, "\(error)")
        }
    }

    func testStreamedSaveGrouping() {
        let busy = "Save failed: resume a moment, then retry"
        for (error, category) in allStreamedErrors {
            let text = message(.save, error)
            if category == .pendingWork {
                XCTAssertEqual(text, busy, "\(error)")
            } else {
                XCTAssertEqual(text, "Save failed: could not write the file", "\(error)")
            }
        }
        XCTAssertEqual(BitmapFont.normalize(busy), busy)
        XCTAssertTrue(busy.allSatisfy(\.isASCII))
        XCTAssertLessThanOrEqual(busy.count, 48)
    }

    func testEveryMessageIsShortPlainAndFreeOfInternals() {
        for operation in RunPersistenceOperation.allCases {
            for error in everyError {
                let text = message(operation, error)
                let context = "\(operation) \(error): \(text)"
                XCTAssertFalse(text.isEmpty, context)
                XCTAssertEqual(BitmapFont.normalize(text), text, context)
                XCTAssertLessThanOrEqual(text.count, 48, context)
                for banned in ["SaveError", "error ", "(", "?", "operation"] {
                    XCTAssertFalse(text.contains(banned), "\(banned) in \(context)")
                }
            }
        }
    }

    func testLoadGrouping() {
        XCTAssertEqual(message(.load, SaveError.digestMismatch(stored: 1, recomputed: 2)), "Slot 2: save is damaged")
        XCTAssertEqual(message(.load, SaveError.truncatedInput(neededBytes: 2, availableBytes: 1)), "Slot 2: save is damaged")
        XCTAssertEqual(message(.load, SaveStoreError.corruptedSave), "Slot 2: save is damaged")
        XCTAssertEqual(message(.load, SaveStoreError.jsonDecodeFailed(Underlying())), "Slot 2: save is damaged")
        XCTAssertEqual(message(.load, SaveError.unknownFormatVersion(99)), "Slot 2: save is from another game version")
        XCTAssertEqual(message(.load, SaveError.unknownMaterial(250)), "Slot 2: save is from another game version")
        XCTAssertEqual(message(.load, SaveStoreError.missingFile("slot_2.nrsv")), "Slot 2 is empty")
        XCTAssertEqual(message(.load, SaveStoreError.readFailed(Underlying())), "Slot 2: could not read the save")
        XCTAssertEqual(message(.load, Underlying()), "Slot 2: could not read the save")
    }

    func testSaveGrouping() {
        let write = "Save failed: could not write the file"
        XCTAssertEqual(message(.save, SaveStoreError.writeFailed(Underlying())), write)
        XCTAssertEqual(message(.save, SaveStoreError.jsonEncodeFailed(Underlying())), write)
        XCTAssertEqual(message(.save, SaveStoreError.oversizedData(300_000_000)), write)
        XCTAssertEqual(message(.save, Underlying()), write)
        for refusal in allRefusals {
            XCTAssertEqual(message(.save, refusal), "Save failed: " + refusal.playerText)
        }
    }

    func testDeleteGrouping() {
        for error in everyError {
            XCTAssertEqual(message(.delete, error), "Slot 2: could not delete the save")
        }
    }

    func testDoesNotShowLocalizedDescription() {
        let error = NSError(domain: "Unrelated", code: 7, userInfo: [NSLocalizedDescriptionKey: "secret words"])
        for operation in RunPersistenceOperation.allCases {
            XCTAssertFalse(message(operation, error).contains("secret"))
        }
    }

    func testNormalizeMapsTypographicQuotesAndEnDash() {
        XCTAssertEqual(BitmapFont.normalize("couldn\u{2019}t \u{201C}x\u{201D}"), "couldn't \"x\"")
        XCTAssertEqual(BitmapFont.normalize("\u{2018}a\u{2019} a\u{2013}b"), "'a' a-b")
    }
}
