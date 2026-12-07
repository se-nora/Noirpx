import XCTest
import GamePersistence
@testable import GamePresentation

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
}
