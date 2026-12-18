import XCTest
import GamePersistence
@testable import GamePresentation
import SimulationCore

/// The pure slot picker decisions the host applies (`SlotPickerFlow.action`).
final class SlotPickerFlowTests: XCTestCase {

    private func meta(_ slot: Int) -> SaveSlotMetadata {
        SaveSlotMetadata(
            slotIndex: slot, seed: 7, level: 1, biomeName: "caverns", depthY: 0, runGold: 0,
            playTimeTicks: 0, saveDate: Date(timeIntervalSince1970: 1_765_000_000),
            formatVersion: 1, fileSize: 100
        )
    }

    private func action(
        _ tag: DisplayActionTag,
        picker: SlotPickerMode? = nil,
        statuses: [SaveSlotStatus]? = nil,
        loadPending: Bool = false
    ) -> SlotPickerAction {
        SlotPickerFlow.action(
            for: tag, picker: picker,
            statuses: statuses ?? [.occupied(meta(1)), .corrupted, .empty],
            loadPending: loadPending
        )
    }

    func testContinueOpensPickerWithZeroOneOrTwoSaves() {
        let variants: [[SaveSlotStatus]] = [
            SaveSlotStatus.allEmpty,
            [.occupied(meta(1)), .empty, .empty],
            [.occupied(meta(1)), .occupied(meta(2)), .empty],
            [.corrupted, .corrupted, .corrupted],
        ]
        for statuses in variants {
            XCTAssertEqual(action(.titleContinue, statuses: statuses), .open(.load), "\(statuses)")
        }
    }

    func testContinueIgnoredWhileLoadPendingOrPickerOpen() {
        XCTAssertEqual(action(.titleContinue, loadPending: true), .ignore)
        XCTAssertEqual(action(.titleContinue, picker: .load), .ignore)
        XCTAssertEqual(action(.titleContinue, picker: .load, loadPending: true), .ignore)
    }

    func testSelectOccupiedSlotLoadsIt() {
        let statuses: [SaveSlotStatus] = [.empty, .occupied(meta(2)), .occupied(meta(3))]
        XCTAssertEqual(action(.slotPickerSelect(2), picker: .load, statuses: statuses), .load(slot: 2))
        XCTAssertEqual(action(.slotPickerSelect(3), picker: .load, statuses: statuses), .load(slot: 3))
    }

    func testSelectEmptyCorruptedOrOutOfRangeSlotIsIgnored() {
        XCTAssertEqual(action(.slotPickerSelect(2), picker: .load), .ignore, "corrupted")
        XCTAssertEqual(action(.slotPickerSelect(3), picker: .load), .ignore, "empty")
        XCTAssertEqual(action(.slotPickerSelect(0), picker: .load), .ignore)
        XCTAssertEqual(action(.slotPickerSelect(4), picker: .load), .ignore)
        XCTAssertEqual(action(.slotPickerSelect(-1), picker: .load), .ignore)
        XCTAssertEqual(action(.slotPickerSelect(1), picker: .load, statuses: []), .ignore)
    }

    func testSelectIgnoredWhileClosedOrLoadPending() {
        XCTAssertEqual(action(.slotPickerSelect(1), picker: nil), .ignore)
        XCTAssertEqual(action(.slotPickerSelect(1), picker: .load, loadPending: true), .ignore)
    }

    func testCloseClosesOnlyAnOpenPicker() {
        XCTAssertEqual(action(.slotPickerClose, picker: .load), .close)
        XCTAssertEqual(action(.slotPickerClose, picker: .load, loadPending: true), .close)
        XCTAssertEqual(action(.slotPickerClose, picker: nil), .ignore)
    }

    func testOtherTagsAreIgnored() {
        for tag in [DisplayActionTag.titleNewRun, .titleSettings, .titleQuit, .titleSeedEntry, .pauseResume] {
            XCTAssertEqual(action(tag, picker: .load), .ignore, tag.jsonString)
            XCTAssertEqual(action(tag, picker: nil), .ignore, tag.jsonString)
        }
    }

    // MARK: - Save mode

    private let overwriteSlot1 = SlotConfirmation(kind: .overwrite, slot: 1)

    private func saveAction(
        _ tag: DisplayActionTag,
        picker: SlotPickerMode? = .save,
        confirmation: SlotConfirmation? = nil,
        statuses: [SaveSlotStatus]? = nil,
        loadPending: Bool = false,
        savePending: Bool = false,
        saveAllowed: Bool = true
    ) -> SlotPickerAction {
        SlotPickerFlow.action(
            for: tag, picker: picker, confirmation: confirmation,
            statuses: statuses ?? [.occupied(meta(1)), .corrupted, .empty],
            loadPending: loadPending, savePending: savePending, saveAllowed: saveAllowed
        )
    }

    func testSaveQuitOpensSavePickerWhenAllowed() {
        XCTAssertEqual(saveAction(.pauseSaveQuit, picker: nil), .open(.save))
    }

    func testSaveQuitIgnoredWhenNotAllowedPendingOrPickerOpen() {
        XCTAssertEqual(saveAction(.pauseSaveQuit, picker: nil, saveAllowed: false), .ignore)
        XCTAssertEqual(saveAction(.pauseSaveQuit, picker: nil, savePending: true), .ignore)
        XCTAssertEqual(saveAction(.pauseSaveQuit, picker: .save), .ignore)
        XCTAssertEqual(saveAction(.pauseSaveQuit, picker: .load), .ignore)
        XCTAssertEqual(saveAction(.pauseSaveQuit, picker: nil, confirmation: overwriteSlot1), .ignore)
        // The default call shape never allows saving.
        XCTAssertEqual(action(.pauseSaveQuit, picker: nil), .ignore)
    }

    func testContinueIgnoredWhileConfirmationOpen() {
        XCTAssertEqual(saveAction(.titleContinue, picker: nil, confirmation: overwriteSlot1), .ignore)
    }

    func testSaveSelectEmptySlotSavesAtOnce() {
        XCTAssertEqual(saveAction(.slotPickerSelect(3)), .save(slot: 3))
    }

    func testSaveSelectOccupiedOrCorruptedSlotAsksToOverwrite() {
        XCTAssertEqual(saveAction(.slotPickerSelect(1)), .confirm(SlotConfirmation(kind: .overwrite, slot: 1)))
        let corrupted = saveAction(.slotPickerSelect(2))
        XCTAssertEqual(corrupted, .confirm(SlotConfirmation(kind: .overwrite, slot: 2)))
        XCTAssertNotEqual(corrupted, .save(slot: 2), "a corrupted slot is never treated as empty")
    }

    func testSaveSelectOutOfRangeSlotIsIgnored() {
        for slot in [0, 4, -1] {
            XCTAssertEqual(saveAction(.slotPickerSelect(slot)), .ignore, "slot \(slot)")
        }
        XCTAssertEqual(saveAction(.slotPickerSelect(1), statuses: []), .ignore)
    }

    func testSaveSelectIgnoredWhilePendingOrConfirmationOpen() {
        XCTAssertEqual(saveAction(.slotPickerSelect(3), savePending: true), .ignore)
        XCTAssertEqual(saveAction(.slotPickerSelect(1), savePending: true), .ignore)
        XCTAssertEqual(saveAction(.slotPickerSelect(3), confirmation: overwriteSlot1), .ignore)
        XCTAssertEqual(saveAction(.slotPickerSelect(3), picker: nil), .ignore)
    }

    func testConfirmSavesTheConfirmedSlot() {
        let confirmation = SlotConfirmation(kind: .overwrite, slot: 2)
        XCTAssertEqual(saveAction(.slotOverwriteConfirm, confirmation: confirmation), .save(slot: 2))
    }

    func testConfirmIgnoredWithoutDialogWhilePendingOrInLoadMode() {
        XCTAssertEqual(saveAction(.slotOverwriteConfirm), .ignore)
        XCTAssertEqual(saveAction(.slotOverwriteConfirm, confirmation: overwriteSlot1, savePending: true), .ignore)
        XCTAssertEqual(saveAction(.slotOverwriteConfirm, picker: .load, confirmation: overwriteSlot1), .ignore)
        XCTAssertEqual(saveAction(.slotOverwriteConfirm, picker: nil, confirmation: overwriteSlot1), .ignore)
    }

    func testCancelAndCloseWithDialogOpenCloseOnlyTheDialog() {
        XCTAssertEqual(saveAction(.slotOverwriteCancel, confirmation: overwriteSlot1), .cancelConfirmation)
        XCTAssertEqual(saveAction(.slotPickerClose, confirmation: overwriteSlot1), .cancelConfirmation)
        XCTAssertEqual(saveAction(.slotOverwriteCancel), .ignore)
    }

    func testCloseInSaveModeClosesUnlessSavePending() {
        XCTAssertEqual(saveAction(.slotPickerClose), .close)
        XCTAssertEqual(saveAction(.slotPickerClose, savePending: true), .ignore)
        XCTAssertEqual(saveAction(.slotPickerClose, picker: nil), .ignore)
    }

    func testSaveAllowedUnlessHardcore() {
        XCTAssertTrue(SlotPickerFlow.saveAllowed(runModifiers: .none))
        XCTAssertTrue(SlotPickerFlow.saveAllowed(runModifiers: .noSanctuary))
        XCTAssertTrue(SlotPickerFlow.saveAllowed(runModifiers: .pacifist))
        XCTAssertFalse(SlotPickerFlow.saveAllowed(runModifiers: .hardcore))
    }

    // MARK: - Delete

    private let deleteSlot2 = SlotConfirmation(kind: .delete, slot: 2)
    private let overwriteSlot2 = SlotConfirmation(kind: .overwrite, slot: 2)

    func testLoadSelectIgnoredWhileConfirmationOpen() {
        let statuses: [SaveSlotStatus] = [.occupied(meta(1)), .corrupted, .empty]
        XCTAssertEqual(saveAction(.slotPickerSelect(1), picker: .load, statuses: statuses), .load(slot: 1))
        XCTAssertEqual(
            saveAction(.slotPickerSelect(1), picker: .load, confirmation: deleteSlot2, statuses: statuses),
            .ignore
        )
        XCTAssertEqual(
            saveAction(.slotPickerSelect(1), picker: .load, confirmation: overwriteSlot1, statuses: statuses),
            .ignore
        )
    }

    func testDeleteRequestOnCorruptedSlotAsksToDelete() {
        for picker in [SlotPickerMode.load, .save] {
            XCTAssertEqual(
                saveAction(.slotDeleteRequest(2), picker: picker),
                .confirm(SlotConfirmation(kind: .delete, slot: 2)), "\(picker)"
            )
        }
        let allCorrupted: [SaveSlotStatus] = [.corrupted, .corrupted, .corrupted]
        for slot in 1...3 {
            XCTAssertEqual(
                saveAction(.slotDeleteRequest(slot), statuses: allCorrupted),
                .confirm(SlotConfirmation(kind: .delete, slot: slot))
            )
        }
    }

    func testDeleteRequestIgnoredForEmptyOccupiedOutOfRangeOrClosedPicker() {
        for picker in [SlotPickerMode.load, .save] {
            XCTAssertEqual(saveAction(.slotDeleteRequest(1), picker: picker), .ignore, "occupied")
            XCTAssertEqual(saveAction(.slotDeleteRequest(3), picker: picker), .ignore, "empty")
            for slot in [0, 4, -1] {
                XCTAssertEqual(saveAction(.slotDeleteRequest(slot), picker: picker), .ignore, "slot \(slot)")
            }
            XCTAssertEqual(saveAction(.slotDeleteRequest(2), picker: picker, statuses: []), .ignore)
        }
        XCTAssertEqual(saveAction(.slotDeleteRequest(2), picker: nil), .ignore, "closed picker")
    }

    func testDeleteRequestIgnoredWhilePendingOrConfirmationOpen() {
        XCTAssertEqual(saveAction(.slotDeleteRequest(2), picker: .load, loadPending: true), .ignore)
        XCTAssertEqual(saveAction(.slotDeleteRequest(2), picker: .save, savePending: true), .ignore)
        XCTAssertEqual(saveAction(.slotDeleteRequest(2), confirmation: overwriteSlot2), .ignore)
        XCTAssertEqual(saveAction(.slotDeleteRequest(2), confirmation: deleteSlot2), .ignore)
        XCTAssertEqual(saveAction(.slotDeleteRequest(2), picker: .load, confirmation: deleteSlot2), .ignore)
    }

    func testDeleteConfirmDeletesOnlyOpenDeleteConfirmation() {
        for picker in [SlotPickerMode.load, .save] {
            XCTAssertEqual(
                saveAction(.slotDeleteConfirm, picker: picker, confirmation: deleteSlot2),
                .delete(slot: 2), "\(picker)"
            )
            XCTAssertEqual(saveAction(.slotDeleteConfirm, picker: picker), .ignore, "no dialog")
            XCTAssertEqual(
                saveAction(.slotDeleteConfirm, picker: picker, confirmation: overwriteSlot2),
                .ignore, "overwrite dialog"
            )
            XCTAssertEqual(
                saveAction(.slotDeleteConfirm, picker: picker, confirmation: deleteSlot2, loadPending: true),
                .ignore, "load pending"
            )
            XCTAssertEqual(
                saveAction(.slotDeleteConfirm, picker: picker, confirmation: deleteSlot2, savePending: true),
                .ignore, "save pending"
            )
        }
        XCTAssertEqual(saveAction(.slotDeleteConfirm, picker: nil, confirmation: deleteSlot2), .ignore, "no picker")
    }

    func testDeleteTagsNeverSaveOrAskToOverwriteInSaveMode() {
        let confirmations: [SlotConfirmation?] = [nil, overwriteSlot2, deleteSlot2]
        let statusVariants: [[SaveSlotStatus]] = [
            [.occupied(meta(1)), .corrupted, .empty],
            [.corrupted, .corrupted, .corrupted],
            SaveSlotStatus.allEmpty,
            [.occupied(meta(1)), .occupied(meta(2)), .occupied(meta(3))],
        ]
        let tags: [DisplayActionTag] = [.slotDeleteRequest(2), .slotDeleteConfirm, .slotDeleteCancel]
        for tag in tags {
            for confirmation in confirmations {
                for statuses in statusVariants {
                    let result = saveAction(tag, confirmation: confirmation, statuses: statuses)
                    let label = "\(tag.jsonString) \(String(describing: confirmation)) \(statuses)"
                    if case .save = result { XCTFail("saved: \(label)") }
                    if case .confirm(let asked) = result {
                        XCTAssertEqual(asked.kind, .delete, label)
                    }
                }
            }
        }
        XCTAssertEqual(saveAction(.slotOverwriteConfirm, confirmation: deleteSlot2), .ignore)
    }

    func testDeleteCancelAndCloseCloseOnlyTheDialog() {
        for picker in [SlotPickerMode.load, .save] {
            XCTAssertEqual(
                saveAction(.slotDeleteCancel, picker: picker, confirmation: deleteSlot2),
                .cancelConfirmation, "\(picker)"
            )
            XCTAssertEqual(
                saveAction(.slotPickerClose, picker: picker, confirmation: deleteSlot2),
                .cancelConfirmation, "\(picker)"
            )
            XCTAssertEqual(saveAction(.slotDeleteCancel, picker: picker), .ignore, "no dialog")
        }
    }

    // MARK: - Summary lines

    private func cardMetadata(sanctuaryNextLevel: Int? = nil) -> SaveSlotMetadata {
        SaveSlotMetadata(
            slotIndex: 1, seed: 4242, level: 2, biomeName: "fungal", depthY: 87, runGold: 256,
            playTimeTicks: 18_000, saveDate: Date(timeIntervalSince1970: 1_765_000_000),
            formatVersion: 1, fileSize: 100, sanctuaryNextLevel: sanctuaryNextLevel
        )
    }

    func testSanctuarySlotCardNamesNextLevel() {
        let time = HUDLayout.formatPlayTime(18_000)
        let lines = SlotPickerStyle.summaryLines(cardMetadata(sanctuaryNextLevel: 3), maxWidth: 400)
        XCTAssertEqual(lines, ["Seed 4242", "Sanctuary  Next level 3", "Gold 256  Time \(time)"])
    }

    func testCaveSlotCardUnchanged() {
        let time = HUDLayout.formatPlayTime(18_000)
        let lines = SlotPickerStyle.summaryLines(cardMetadata(), maxWidth: 400)
        XCTAssertEqual(lines, ["Seed 4242", "Level 2  fungal  Depth 87", "Gold 256  Time \(time)"])
    }
}
