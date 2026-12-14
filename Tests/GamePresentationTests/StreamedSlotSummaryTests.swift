import XCTest
import GamePersistence
@testable import GamePresentation
import SimulationCore

/// A streamed-run slot shows its kind, depth and play time, never the Cave
/// Run's level and gold, which a streamed run does not have.
final class StreamedSlotSummaryTests: XCTestCase {
    private let streamedMeta = SaveSlotMetadata(
        slotIndex: 1, seed: 12345, level: 0, biomeName: "corridor", depthY: 2_048, runGold: 0,
        playTimeTicks: 36000, saveDate: Date(timeIntervalSince1970: 1_765_000_000),
        formatVersion: 1, fileSize: 100, runKind: .streamed
    )

    func testStreamedSummaryLinesNameKindDepthAndTime() {
        let lines = SlotPickerStyle.summaryLines(streamedMeta, maxWidth: 400)
        let time = HUDLayout.formatPlayTime(36000)
        XCTAssertEqual(lines, ["Seed 12345", "Streamed run  Depth 2048", "corridor  Time \(time)"])
        for line in lines {
            XCTAssertFalse(line.contains("Level"), line)
            XCTAssertFalse(line.contains("Gold"), line)
        }
    }

    func testStreamedAccessibilityValueNamesKindDepthAndTime() throws {
        let state = DisplayListState(
            version: "v0", worldKind: .cave, seed: 42, worldWidth: 256, worldHeight: 128,
            tick: 0, selectedMaterial: .sand, titleScreen: true,
            saveSlotStatuses: [.occupied(streamedMeta)], slotPicker: .load
        )
        let value = try XCTUnwrap(HUDAccessibility.value(for: .slotPickerSelect(1), state: state))
        let time = HUDLayout.formatPlayTime(36000)
        XCTAssertTrue(value.hasPrefix("Seed 12345, streamed run, depth 2048, time \(time), saved "), value)
        XCTAssertFalse(value.contains("level"), value)
    }
}
