/// Play time across level transitions: the sanctuary and every new level restart the
/// simulation tick, so `runStartTick` is rebased to keep elapsed play time.
@testable import SimulationCore
import GamePersistence
import WorldTestSupport
import XCTest

final class CaveRunPlayTimeTests: XCTestCase {

    private func advance(_ run: inout CaveRun, ticks: Int) throws {
        for _ in 0..<ticks {
            try run.advance(horizontal: 0, jump: false)
        }
    }

    private func makeRun(modifiers: RunModifiers = .none) throws -> CaveRun {
        try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, modifiers: modifiers)
    }

    /// A run that played 30 ticks of level 1 and passed through the sanctuary into level 2.
    private func makeLevelTwoRun() throws -> CaveRun {
        var run = try makeRun()
        try advance(&run, ticks: 30)
        XCTAssertTrue(run.requestLevelComplete())
        var sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        return try XCTUnwrap(sanctuary.exitSanctuary())
    }

    func testSanctuaryPathKeepsPlayTime() throws {
        var run = try makeRun()
        try advance(&run, ticks: 30)
        XCTAssertTrue(run.requestLevelComplete())
        let latched = run.playTimeTicks
        XCTAssertEqual(latched, 30)

        var sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        XCTAssertEqual(sanctuary.playTimeTicks, latched, "entering the sanctuary")
        try advance(&sanctuary, ticks: 5)
        XCTAssertEqual(sanctuary.playTimeTicks, latched + 5, "in the sanctuary")

        var next = try XCTUnwrap(sanctuary.exitSanctuary())
        XCTAssertEqual(next.level, 2)
        XCTAssertEqual(next.playTimeTicks, latched + 5, "leaving the sanctuary")
        try advance(&next, ticks: 7)
        XCTAssertEqual(next.playTimeTicks, latched + 12, "in level 2")
    }

    func testNoSanctuaryPathKeepsPlayTime() throws {
        var run = try makeRun(modifiers: .noSanctuary)
        try advance(&run, ticks: 30)
        XCTAssertTrue(run.requestLevelComplete())
        let latched = run.playTimeTicks

        var next = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        XCTAssertEqual(next.level, 2)
        XCTAssertEqual(next.sanctuaryState, .notInSanctuary)
        XCTAssertEqual(next.playTimeTicks, latched, "entering level 2")
        try advance(&next, ticks: 7)
        XCTAssertEqual(next.playTimeTicks, latched + 7, "in level 2")
    }

    func testSaveRoundTripOfLevelTwoKeepsPlayTime() throws {
        var run = try makeLevelTwoRun()
        try advance(&run, ticks: 7)
        XCTAssertEqual(run.playTimeTicks, 37)
        XCTAssertGreaterThan(run.runStartTick, run.currentTick, "the origin is rebased below tick 0")

        let codec = SaveCodec()
        let state = try codec.decodeRun(codec.encodeRun(run))
        let restored = try CaveRun.restore(from: state)
        XCTAssertEqual(restored.playTimeTicks, run.playTimeTicks)

        let metadata = SaveSlotMetadata.from(run: restored, slot: 1, date: .distantPast, fileSize: 1)
        XCTAssertEqual(metadata.playTimeTicks, run.playTimeTicks)
    }

    /// Level-1 saves hold `runStartTick` at or before the tick, as earlier builds wrote them.
    func testLevelOneSaveReadsPlayTimeAsTickMinusStart() throws {
        var run = try makeRun()
        try advance(&run, ticks: 30)

        let codec = SaveCodec()
        let state = try codec.decodeRun(codec.encodeRun(run))
        XCTAssertEqual(state.runStartTick, 1)
        let restored = try CaveRun.restore(from: state)
        XCTAssertEqual(restored.playTimeTicks, restored.currentTick - restored.runStartTick)
        XCTAssertEqual(restored.playTimeTicks, 30)
    }

    func testGrantGoldAddsAndSaturates() throws {
        var run = try makeRun()
        run.grantGold(40)
        run.grantGold(2)
        XCTAssertEqual(run.runGold, 42)
        run.grantGold(Int.max)
        XCTAssertEqual(run.runGold, Int.max)
    }
}
