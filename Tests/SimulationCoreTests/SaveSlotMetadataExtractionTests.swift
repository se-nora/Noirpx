/// Tests for SaveSlotMetadata extraction from CaveRun.
/// Verifies that every metadata field maps correctly from a live run.
@testable import SimulationCore
import GamePersistence
import WorldTestSupport
import XCTest

final class SaveSlotMetadataExtractionTests: XCTestCase {

    /// Verify extraction maps all fields correctly from a known CaveRun.
    /// Constructs a run at a specific seed/level, advances it, then extracts
    /// metadata and asserts exact values.
    func testExtraction() throws {
        let seed: UInt64 = DailyWorld.seed
        let level = 3
        let slot = 2
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let fileSize = 12345

        // Create a run with known parameters.
        var run = try CaveRun(seed: seed, width: 256, height: 128, level: level)

        // Advance a known number of ticks so playTimeTicks > 0.
        // At init, runStartTick = 1 (after initial advance), currentTick = 1.
        // After 3 advances, currentTick = 4, playTimeTicks = 3.
        for _ in 1...3 {
            try run.advance(horizontal: 0, jump: false)
        }

        let metadata = SaveSlotMetadata.from(
            run: run,
            slot: slot,
            date: date,
            fileSize: fileSize
        )

        // Verify every field.
        XCTAssertEqual(metadata.slotIndex, slot)
        XCTAssertEqual(metadata.seed, run.seed)
        XCTAssertEqual(metadata.level, run.level)
        XCTAssertEqual(metadata.biomeName, run.biomeName)
        // Depth is character Y minus world spawn Y.
        let expectedDepthY = run.character.position.y - run.world.spawn.y
        XCTAssertEqual(metadata.depthY, expectedDepthY)
        XCTAssertEqual(metadata.runGold, run.runGold)
        // playTimeTicks = currentTick - runStartTick
        let expectedPlayTime = run.currentTick - run.runStartTick
        XCTAssertEqual(metadata.playTimeTicks, expectedPlayTime)
        XCTAssertEqual(metadata.saveDate, date)
        XCTAssertEqual(metadata.formatVersion, SaveCodec.runFormatVersion)
        XCTAssertEqual(metadata.fileSize, fileSize)
        XCTAssertEqual(metadata.health, run.health)
        XCTAssertEqual(metadata.maxHealth, run.maxHealth + run.perkMaxHealthBonus)
        XCTAssertEqual(metadata.wandSummary, SaveSlotMetadataExtraction.wandSummary(run.wands[0]))
    }

    func testMetadataExtractionSetsSanctuaryNextLevel() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128, level: 1)
        XCTAssertNil(SaveSlotMetadata.from(run: run, slot: 1, date: .distantPast, fileSize: 1).sanctuaryNextLevel)

        run.levelComplete = true
        let sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: RecipeRegistry.standard.recipes.map { $0.id }))
        let metadata = SaveSlotMetadata.from(run: sanctuary, slot: 1, date: .distantPast, fileSize: 1)
        XCTAssertEqual(metadata.sanctuaryNextLevel, 2)
        XCTAssertEqual(metadata.level, sanctuary.level)
    }

    func testWandSummaryWording() throws {
        func spell(_ id: String) throws -> Spell {
            Spell(blueprint: try XCTUnwrap(RecipeRegistry.blueprintById[id], id))
        }
        let firebolt = try spell("firebolt")
        let waterjet = try spell("waterjet")
        let iceShard = try spell("ice_shard")
        let cases: [(slots: [Spell?], expected: String)] = [
            ([firebolt, nil, nil, nil], "Firebolt"),
            ([nil, firebolt, waterjet, iceShard], "Firebolt +2"),
            ([nil, nil, nil, nil], "No spells"),
        ]
        for item in cases {
            XCTAssertEqual(SaveSlotMetadataExtraction.wandSummary(Wand(slots: item.slots)), item.expected)
        }
    }

    /// Verify extraction works for different seeds.
    func testExtractionMultipleSeeds() throws {
        for seed in DailyWorld.seeds {
            var run = try CaveRun(seed: seed, width: 256, height: 128, level: 1)
            for _ in 1...3 {
                try run.advance(horizontal: 0, jump: false)
            }

            let metadata = SaveSlotMetadata.from(
                run: run,
                slot: 1,
                date: .distantPast,
                fileSize: 9999
            )

            XCTAssertEqual(metadata.slotIndex, 1)
            XCTAssertEqual(metadata.seed, seed)
            XCTAssertEqual(metadata.level, run.level)
            XCTAssertEqual(metadata.biomeName, run.biomeName)
            XCTAssertEqual(metadata.depthY, run.character.position.y - run.world.spawn.y)
            XCTAssertEqual(metadata.runGold, run.runGold)
            XCTAssertEqual(metadata.playTimeTicks, run.currentTick - run.runStartTick)
            XCTAssertEqual(metadata.saveDate.timeIntervalSince1970, Date.distantPast.timeIntervalSince1970)
            XCTAssertEqual(metadata.formatVersion, SaveCodec.runFormatVersion)
            XCTAssertEqual(metadata.fileSize, 9999)
        }
    }
}