/// The `CaveRun` material palette: how `collectFluid` fills it, when
/// `paintFromPalette` spends it, and where it survives (levels, not saves).
@testable import SimulationCore
import WorldTestSupport
import XCTest

final class MaterialPaletteTests: XCTestCase {

    // MARK: - Helpers

    /// Player body spans x 50...56, y 5...20 on a solid floor at y = 4. The
    /// camera center is (53, 13), so reach spans x 49...57, y 9...17.
    private let playerPosition = CellPosition(x: 50, y: 5)
    /// One-cell cups; the first two are within reach, `cupFar` is not.
    private let cupRight = CellPosition(x: 57, y: 10)
    private let cupLeft = CellPosition(x: 49, y: 10)
    private let cupFar = CellPosition(x: 61, y: 10)
    /// Indestructible cell within reach.
    private let wallCell = CellPosition(x: 57, y: 13)

    private func makeRun(liquids: [CellPosition: Material] = [:]) throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for x in 0..<64 {
            cells[CellPosition(x: x, y: 4)] = .solid
        }
        for cup in [cupRight, cupLeft, cupFar] {
            for x in (cup.x - 1)...(cup.x + 1) {
                cells[CellPosition(x: x, y: cup.y - 1)] = .solid
            }
            cells[CellPosition(x: cup.x - 1, y: cup.y)] = .solid
            cells[CellPosition(x: cup.x + 1, y: cup.y)] = .solid
        }
        cells[wallCell] = .sanctuaryWall
        cells.merge(liquids) { _, new in new }
        return try CaveRun.authored(seed: 7, width: 64, height: 32, cells: cells,
                                    playerPosition: playerPosition)
    }

    private func attach(to run: inout CaveRun) -> MockAudioPlayback {
        let mock = MockAudioPlayback()
        run.setAudioPlayback(mock)
        mock.reset()
        return mock
    }

    private func flaskEvents(_ mock: MockAudioPlayback) -> [AudioEvent] {
        mock.recordedCalls().filter {
            switch $0 {
            case .flaskCollect, .flaskPour, .flaskThrow: return true
            default: return false
            }
        }
    }

    private func material(_ run: CaveRun, at position: CellPosition) -> Material {
        run.simulation.materialForGameplay(at: position)
    }

    private func worldCount(_ material: Material, in run: CaveRun) throws -> Int {
        let snapshot = run.simulation.snapshot
        var count = 0
        for y in 0..<32 {
            for x in 0..<64 where try snapshot.material(at: CellPosition(x: x, y: y)) == material {
                count += 1
            }
        }
        return count
    }

    /// The paint call returns false, and one tick later neither the palette,
    /// the target cell nor the world's count of `material` has changed.
    private func assertPaintRejected(_ run: inout CaveRun, _ painted: Material, at position: CellPosition,
                                     file: StaticString = #filePath, line: UInt = #line) throws {
        let palette = run.materialPalette
        let target = material(run, at: position)
        let count = try worldCount(painted, in: run)
        XCTAssertFalse(run.paintFromPalette(material: painted, at: position), file: file, line: line)
        try run.testAdvanceSimulation()
        XCTAssertEqual(run.materialPalette, palette, file: file, line: line)
        XCTAssertEqual(material(run, at: position), target, file: file, line: line)
        XCTAssertEqual(try worldCount(painted, in: run), count, file: file, line: line)
    }

    // MARK: - Collecting

    func testNewRunPaletteIsEmptyAndListsMaterialsByRawValue() throws {
        let generated = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        XCTAssertTrue(generated.materialPalette.isEmpty)
        var run = try makeRun()
        XCTAssertTrue(run.materialPalette.isEmpty)
        XCTAssertEqual(run.paletteMaterials, [])

        for added in [Material.acid, .water, .blood, .oil] {
            run.testSetPaletteCount(1, for: added)
        }
        XCTAssertEqual(run.paletteMaterials, [.water, .oil, .acid, .blood])
    }

    func testCollectFluidFillsPaletteAndFlask() throws {
        var run = try makeRun(liquids: [cupRight: .water])
        XCTAssertTrue(run.collectFluid(at: cupRight))
        XCTAssertEqual(run.paletteCount(for: .water), 1)
        XCTAssertEqual(run.flask.contents, [.water: 1])
        try run.testAdvanceSimulation()
        XCTAssertEqual(material(run, at: cupRight), .empty)
    }

    func testCollectFluidAtCapKeepsPaletteAt99() throws {
        var run = try makeRun(liquids: [cupRight: .water])
        run.testSetPaletteCount(99, for: .water)
        XCTAssertTrue(run.collectFluid(at: cupRight))
        XCTAssertEqual(run.paletteCount(for: .water), 99)
        XCTAssertEqual(run.flask.contents, [.water: 1])
    }

    func testFullSlotsSkipNewMaterialButGrowExistingOne() throws {
        var run = try makeRun(liquids: [cupRight: .blood, cupLeft: .water])
        for stored in [Material.water, .oil, .acid, .steam, .lava, .slime, .magicLiquid, .ice] {
            run.testSetPaletteCount(5, for: stored)
        }

        XCTAssertTrue(run.collectFluid(at: cupRight))
        XCTAssertEqual(run.flask.contents[.blood], 1)
        XCTAssertNil(run.materialPalette[.blood])
        XCTAssertEqual(run.materialPalette.count, 8)

        XCTAssertTrue(run.collectFluid(at: cupLeft))
        XCTAssertEqual(run.paletteCount(for: .water), 6)
        XCTAssertEqual(run.materialPalette.count, 8)
    }

    func testCollectWithFullFlaskChangesNothing() throws {
        var run = try makeRun(liquids: [cupRight: .water])
        _ = run.flask.collect(material: .water, cells: 16)
        let mock = attach(to: &run)
        XCTAssertFalse(run.collectFluid(at: cupRight))
        try run.testAdvanceSimulation()
        XCTAssertTrue(run.materialPalette.isEmpty)
        XCTAssertEqual(material(run, at: cupRight), .water)
        XCTAssertEqual(flaskEvents(mock), [])
    }

    func testCollectWhileLatchedDoesNotFillPalette() throws {
        var run = try makeRun(liquids: [cupRight: .water])
        XCTAssertTrue(run.requestLevelComplete())
        XCTAssertTrue(run.collectFluid(at: cupRight))
        XCTAssertTrue(run.materialPalette.isEmpty)
    }

    // MARK: - Painting

    func testPaintPlacesCellAndRemovesSpentKey() throws {
        var run = try makeRun()
        run.testSetPaletteCount(2, for: .water)

        XCTAssertTrue(run.paintFromPalette(material: .water, at: cupRight))
        XCTAssertEqual(run.paletteCount(for: .water), 1)
        try run.testAdvanceSimulation()
        XCTAssertTrue(run.paintFromPalette(material: .water, at: cupLeft))
        try run.testAdvanceSimulation()

        XCTAssertNil(run.materialPalette[.water])
        XCTAssertEqual(material(run, at: cupRight), .water)
        XCTAssertEqual(material(run, at: cupLeft), .water)
        XCTAssertEqual(try worldCount(.water, in: run), 2)
    }

    func testPaintEmitsNoAudioAndLeavesFlaskUntouched() throws {
        var run = try makeRun()
        run.testSetPaletteCount(1, for: .water)
        let mock = attach(to: &run)

        XCTAssertTrue(run.paintFromPalette(material: .water, at: cupRight))
        XCTAssertEqual(mock.recordedCalls(), [])
        try run.testAdvanceSimulation()

        XCTAssertEqual(material(run, at: cupRight), .water)
        XCTAssertEqual(flaskEvents(mock), [])
        XCTAssertTrue(run.flask.contents.isEmpty)
    }

    func testPaintRejectsMaterialNotInPalette() throws {
        var run = try makeRun()
        run.testSetPaletteCount(3, for: .oil)
        try assertPaintRejected(&run, .water, at: cupRight)
    }

    func testPaintRejectsDeadOrLatchedRun() throws {
        var dead = try makeRun()
        dead.testSetPaletteCount(3, for: .water)
        dead.damagePlayer(thousandths: dead.healthThousandths, cause: .fire)
        XCTAssertEqual(dead.outcome, .died)
        try assertPaintRejected(&dead, .water, at: cupRight)

        var latched = try makeRun()
        latched.testSetPaletteCount(3, for: .water)
        XCTAssertTrue(latched.requestLevelComplete())
        try assertPaintRejected(&latched, .water, at: cupRight)
    }

    func testPaintRejectsOutOfReach() throws {
        var run = try makeRun()
        run.testSetPaletteCount(3, for: .water)
        try assertPaintRejected(&run, .water, at: cupFar)
    }

    func testPaintRejectsNonEmptyTargets() throws {
        var run = try makeRun(liquids: [cupRight: .water])
        run.testSetPaletteCount(3, for: .blood)
        try assertPaintRejected(&run, .blood, at: cupRight)
        try assertPaintRejected(&run, .blood, at: wallCell)
    }

    func testPaintRejectsCharacterBody() throws {
        var run = try makeRun()
        run.testSetPaletteCount(3, for: .water)
        try assertPaintRejected(&run, .water, at: CellPosition(x: 53, y: 13))
    }

    func testPaintRejectsEmptyAndIndestructibleMaterials() throws {
        var run = try makeRun()
        run.testSetPaletteCount(3, for: .sanctuaryWall)
        run.testSetPaletteCount(3, for: .empty)
        try assertPaintRejected(&run, .sanctuaryWall, at: cupRight)
        try assertPaintRejected(&run, .empty, at: cupRight)
        XCTAssertEqual(try worldCount(.sanctuaryWall, in: run), 1)
    }

    // MARK: - Session state

    func testPaletteIsNotInSessionDigest() throws {
        var run = try makeRun()
        let sessionDigest = run.sessionDigest
        let snapshotDigest = run.simulation.snapshot.digest
        run.testSetPaletteCount(5, for: .water)
        XCTAssertEqual(run.sessionDigest, sessionDigest)
        XCTAssertEqual(run.simulation.snapshot.digest, snapshotDigest)
    }

    func testPaletteCarriesAcrossLevelTransitions() throws {
        let expected: [Material: Int] = [.water: 5, .oil: 2]
        func latchedRun(modifiers: RunModifiers) throws -> CaveRun {
            var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, modifiers: modifiers)
            run.testSetPaletteCount(5, for: .water)
            run.testSetPaletteCount(2, for: .oil)
            run.levelComplete = true
            return run
        }

        var run = try latchedRun(modifiers: .none)
        var sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        XCTAssertEqual(sanctuary.materialPalette, expected)
        let next = try XCTUnwrap(sanctuary.exitSanctuary())
        XCTAssertEqual(next.level, 2)
        XCTAssertEqual(next.materialPalette, expected)

        var skipping = try latchedRun(modifiers: [.noSanctuary])
        let skipped = try XCTUnwrap(skipping.nextLevel(unlockedSpellIds: []))
        XCTAssertEqual(skipped.level, 2)
        XCTAssertEqual(skipped.materialPalette, expected)
    }

    func testRestoreYieldsEmptyPaletteAndKeepsFlask() throws {
        let run = try {
            var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
            _ = run.flask.collect(material: .water, cells: 3)
            run.testSetPaletteCount(5, for: .water)
            return run
        }()
        let wandRuntime = run.wands.indices.map {
            WandController(wand: run.wands[$0], manaPool: ManaPool(),
                           seed: run.seed, wandIndex: $0).saveRuntimeState()
        }
        let state = try XCTUnwrap(run.makeSaveState(wandRuntime: wandRuntime))
        let codec = SaveCodec()
        let restored = try CaveRun.restore(from: codec.decodeRun(codec.encodeRun(state)))

        XCTAssertTrue(restored.materialPalette.isEmpty)
        XCTAssertEqual(restored.flask.contents, [.water: 3])
    }

    // MARK: - Determinism

    func testScriptedCollectAndPaintReplayIsDeterministic() throws {
        var first = try makeRun(liquids: [cupRight: .water, cupLeft: .oil])
        var second = try makeRun(liquids: [cupRight: .water, cupLeft: .oil])
        func act(_ run: inout CaveRun, tick: Int) -> Bool {
            switch tick % 4 {
            case 0: return run.collectFluid(at: cupRight)
            case 1: return run.collectFluid(at: cupLeft)
            case 2: return run.paintFromPalette(material: .water, at: cupRight)
            default: return run.paintFromPalette(material: .oil, at: cupLeft)
            }
        }

        for tick in 0..<12 {
            XCTAssertTrue(act(&first, tick: tick), "tick \(tick)")
            XCTAssertTrue(act(&second, tick: tick), "tick \(tick)")
            try first.testAdvanceSimulation()
            try second.testAdvanceSimulation()
            XCTAssertEqual(first.sessionDigest, second.sessionDigest, "tick \(tick)")
            XCTAssertEqual(first.materialPalette, second.materialPalette, "tick \(tick)")
        }
        XCTAssertEqual(material(first, at: cupRight), .water)
        XCTAssertEqual(material(first, at: cupLeft), .oil)
    }
}
