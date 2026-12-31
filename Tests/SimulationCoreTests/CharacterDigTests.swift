/// `CaveRun.dig(at:)`: when the player may remove a cell, what it touches
/// (nothing but the world), and that scripted digs replay identically.
@testable import SimulationCore
import WorldTestSupport
import XCTest

final class CharacterDigTests: XCTestCase {

    // MARK: - Helpers

    /// Player body spans x 50...56, y 5...20 on a solid floor at y = 4. The
    /// camera center is (53, 13), so reach spans x 49...57, y 9...17.
    private let playerPosition = CellPosition(x: 50, y: 5)
    /// Rock within reach: the middle of the right edge and its top corner.
    private let rockNear = CellPosition(x: 57, y: 13)
    private let rockCorner = CellPosition(x: 57, y: 17)
    /// Rock one column and one row beyond reach.
    private let rockFar = CellPosition(x: 58, y: 13)
    private let rockAbove = CellPosition(x: 57, y: 18)
    /// Empty cell within reach.
    private let airCell = CellPosition(x: 49, y: 11)
    /// Indestructible cell within reach.
    private let wallCell = CellPosition(x: 49, y: 13)

    private func makeRun(seed: UInt64 = 7, extra: [CellPosition: Material] = [:]) throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for x in 0..<64 {
            cells[CellPosition(x: x, y: 4)] = .solid
        }
        for x in 57...59 {
            for y in 5...20 {
                cells[CellPosition(x: x, y: y)] = .solid
            }
        }
        cells[wallCell] = .sanctuaryWall
        cells.merge(extra) { _, new in new }
        return try CaveRun.authored(seed: seed, width: 64, height: 32, cells: cells,
                                    playerPosition: playerPosition)
    }

    private func attach(to run: inout CaveRun) -> MockAudioPlayback {
        let mock = MockAudioPlayback()
        run.setAudioPlayback(mock)
        mock.reset()
        return mock
    }

    private func material(_ run: CaveRun, at position: CellPosition) -> Material {
        run.simulation.materialForGameplay(at: position)
    }

    /// The dig call returns false, and one tick later the session digest, the
    /// snapshot digest and (for an in-bounds target) the target cell match a
    /// control run that never called `dig`. Uses `testAdvanceSimulation`
    /// because `advance` does nothing once the run is dead or latched.
    private func assertDigRejected(at position: CellPosition,
                                   extra: [CellPosition: Material] = [:],
                                   prepare: (inout CaveRun) throws -> Void = { _ in },
                                   file: StaticString = #filePath, line: UInt = #line) throws {
        var run = try makeRun(extra: extra)
        var control = try makeRun(extra: extra)
        try prepare(&run)
        try prepare(&control)
        let inBounds = Simulation.coordinateBounds.contains(position.x)
            && Simulation.coordinateBounds.contains(position.y)
        let before = inBounds ? material(run, at: position) : nil

        XCTAssertFalse(run.dig(at: position), file: file, line: line)
        try run.testAdvanceSimulation()
        try control.testAdvanceSimulation()

        XCTAssertEqual(run.simulation.snapshot.digest, control.simulation.snapshot.digest, file: file, line: line)
        XCTAssertEqual(run.sessionDigest, control.sessionDigest, file: file, line: line)
        if let before {
            XCTAssertEqual(material(run, at: position), before, file: file, line: line)
        }
    }

    // MARK: - Removing cells

    func testDigRemovesRockOnNextTick() throws {
        var run = try makeRun()
        var control = try makeRun()
        XCTAssertEqual(material(run, at: rockNear), .solid)

        XCTAssertTrue(run.dig(at: rockNear))
        XCTAssertEqual(material(run, at: rockNear), .solid)
        try run.testAdvanceSimulation()
        try control.testAdvanceSimulation()

        XCTAssertEqual(material(run, at: rockNear), .empty)
        XCTAssertNotEqual(run.simulation.snapshot.digest, control.simulation.snapshot.digest)
    }

    func testDigReachIsChebyshevFlaskReach() throws {
        var run = try makeRun()
        XCTAssertEqual(material(run, at: rockNear), .solid)
        XCTAssertEqual(material(run, at: rockCorner), .solid)
        XCTAssertTrue(run.dig(at: rockNear))
        XCTAssertTrue(run.dig(at: rockCorner))
        try run.testAdvanceSimulation()
        XCTAssertEqual(material(run, at: rockNear), .empty)
        XCTAssertEqual(material(run, at: rockCorner), .empty)

        XCTAssertEqual(material(try makeRun(), at: rockFar), .solid)
        XCTAssertEqual(material(try makeRun(), at: rockAbove), .solid)
        try assertDigRejected(at: rockFar)
        try assertDigRejected(at: rockAbove)
    }

    // MARK: - Rejections

    func testDigRejectsOutOfCoordinateBounds() throws {
        let edge = Simulation.coordinateBounds
        // Each target is within `flaskReach` of the camera center and outside the
        // body, so only the bounds check rejects it.
        try assertDigRejected(at: CellPosition(x: edge.upperBound + 1, y: 13)) { run in
            run.character = FixtureCharacter(position: CellPosition(x: edge.upperBound - FixtureCharacter.width + 1, y: 5))
        }
        try assertDigRejected(at: CellPosition(x: edge.lowerBound - 1, y: 13)) { run in
            run.character = FixtureCharacter(position: CellPosition(x: edge.lowerBound, y: 5))
        }
        try assertDigRejected(at: CellPosition(x: FixtureCharacter.width, y: edge.upperBound + 1)) { run in
            run.character = FixtureCharacter(position: CellPosition(x: 0, y: edge.upperBound - 11))
        }
        try assertDigRejected(at: CellPosition(x: FixtureCharacter.width, y: edge.lowerBound - 1)) { run in
            run.character = FixtureCharacter(position: CellPosition(x: 0, y: edge.lowerBound - 5))
        }
    }

    func testDigRejectsExtremeCoordinatesWithoutTrapping() throws {
        try assertDigRejected(at: CellPosition(x: Int.max, y: 13))
        try assertDigRejected(at: CellPosition(x: Int.min, y: 13))
        try assertDigRejected(at: CellPosition(x: 53, y: Int.max))
        try assertDigRejected(at: CellPosition(x: 53, y: Int.min))
    }

    func testDigRejectsCellInsideBody() throws {
        let inside = CellPosition(x: 53, y: 13)
        let extra: [CellPosition: Material] = [inside: .solid]
        XCTAssertEqual(material(try makeRun(extra: extra), at: inside), .solid)
        try assertDigRejected(at: inside, extra: extra)
    }

    func testDigRejectsEmptyCell() throws {
        XCTAssertEqual(material(try makeRun(), at: airCell), .empty)
        try assertDigRejected(at: airCell)
    }

    func testDigRejectsSanctuaryWall() throws {
        XCTAssertEqual(material(try makeRun(), at: wallCell), .sanctuaryWall)
        try assertDigRejected(at: wallCell)
    }

    func testDigRejectsDeadRun() throws {
        XCTAssertEqual(material(try makeRun(), at: rockNear), .solid)
        try assertDigRejected(at: rockNear) { run in
            run.damagePlayer(thousandths: run.healthThousandths, cause: .fire)
            XCTAssertEqual(run.outcome, .died)
        }
    }

    func testDigRejectsLatchedLevel() throws {
        XCTAssertEqual(material(try makeRun(), at: rockNear), .solid)
        try assertDigRejected(at: rockNear) { run in
            XCTAssertTrue(run.requestLevelComplete())
        }
    }

    // MARK: - Side effects

    func testDigTouchesNoFlaskPaletteGoldOrAudio() throws {
        var run = try makeRun()
        _ = run.flask.collect(material: .water, cells: 3)
        run.testSetPaletteCount(4, for: .oil)
        run.testSetRunGold(5)
        let mock = attach(to: &run)
        let flask = run.flask
        let palette = run.materialPalette
        let gold = run.runGold
        let pendingGold = run.pendingPlayerAudio.goldCells
        let pendingHealth = run.pendingPlayerAudio.shownHealthBeforeDamage
        XCTAssertEqual(material(run, at: rockNear), .solid)

        XCTAssertTrue(run.dig(at: rockNear))

        XCTAssertTrue(mock.recordedCalls().isEmpty)
        XCTAssertEqual(run.flask, flask)
        XCTAssertEqual(run.materialPalette, palette)
        XCTAssertEqual(run.runGold, gold)
        XCTAssertEqual(run.pendingPlayerAudio.goldCells, pendingGold)
        XCTAssertEqual(run.pendingPlayerAudio.shownHealthBeforeDamage, pendingHealth)

        try run.testAdvanceSimulation()
        XCTAssertEqual(material(run, at: rockNear), .empty)
        XCTAssertEqual(run.flask, flask)
        XCTAssertEqual(run.materialPalette, palette)
        XCTAssertEqual(run.runGold, gold)
    }

    func testDugGoldIsNotCredited() throws {
        let goldCell = CellPosition(x: 57, y: 15)
        // (56, 14) is a body cell; it only stops the powder gold sliding
        // diagonally, as a fixture detail.
        var run = try makeRun(extra: [goldCell: .gold, CellPosition(x: 56, y: 14): .solid])
        XCTAssertEqual(material(run, at: goldCell), .gold)

        XCTAssertTrue(run.dig(at: goldCell))
        // Only the simulation advances: a full `advance` collects adjacent gold first.
        try run.testAdvanceSimulation()

        XCTAssertEqual(material(run, at: goldCell), .empty)
        XCTAssertEqual(run.runGold, 0)
        XCTAssertEqual(run.pendingPlayerAudio.goldCells, 0)
    }

    func testRepeatedSameTickDigEachEnqueues() throws {
        var twice = try makeRun()
        var once = try makeRun()
        XCTAssertEqual(material(twice, at: rockNear), .solid)

        XCTAssertTrue(twice.dig(at: rockNear))
        XCTAssertTrue(twice.dig(at: rockNear))
        XCTAssertTrue(once.dig(at: rockNear))
        try twice.testAdvanceSimulation()
        try once.testAdvanceSimulation()

        XCTAssertEqual(material(twice, at: rockNear), .empty)
        XCTAssertEqual(twice.simulation.snapshot.digest, once.simulation.snapshot.digest)
    }

    // MARK: - Determinism

    func testScriptedDigReplayIsDeterministic() throws {
        let targets: [Int: CellPosition] = [0: rockNear, 2: CellPosition(x: 57, y: 14),
                                            4: CellPosition(x: 57, y: 12), 6: rockCorner]
        func play(_ run: inout CaveRun, skipping skipped: Int? = nil) throws {
            for tick in 0..<12 {
                if let target = targets[tick], tick != skipped {
                    XCTAssertTrue(run.dig(at: target), "tick \(tick)")
                }
                try run.advance(horizontal: 0, jump: false)
            }
        }

        var first = try makeRun()
        var second = try makeRun()
        for tick in 0..<12 {
            if let target = targets[tick] {
                XCTAssertTrue(first.dig(at: target), "tick \(tick)")
                XCTAssertTrue(second.dig(at: target), "tick \(tick)")
            }
            try first.advance(horizontal: 0, jump: false)
            try second.advance(horizontal: 0, jump: false)
            XCTAssertEqual(first.simulation.snapshot.digest, second.simulation.snapshot.digest, "tick \(tick)")
            XCTAssertEqual(first.sessionDigest, second.sessionDigest, "tick \(tick)")
        }
        XCTAssertEqual(first.outcome, .playing)
        XCTAssertFalse(first.levelComplete)

        var withoutTickFourDig = try makeRun()
        try play(&withoutTickFourDig, skipping: 4)
        XCTAssertNotEqual(withoutTickFourDig.simulation.snapshot.digest, first.simulation.snapshot.digest)

        var otherSeed = try makeRun(seed: DailyWorld.seeds[1])
        try play(&otherSeed)
        XCTAssertNotEqual(otherSeed.simulation.snapshot.digest, first.simulation.snapshot.digest)
    }
}
