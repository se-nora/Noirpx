/// Tests for `CaveRun.authored`: an authored world stamped at tick 1 with no
/// generated content, used by sandbox scenarios.
@testable import SimulationCore
import XCTest

final class CaveRunAuthoredTests: XCTestCase {
    private let player = CellPosition(x: 10, y: 4)

    /// Inert materials only: tick 1 also runs material physics, so a falling or
    /// reacting material could already have moved when the snapshot is read.
    private func inertCells() -> [CellPosition: Material] {
        var cells: [CellPosition: Material] = [:]
        for x in 0..<64 {
            cells[CellPosition(x: x, y: 0)] = .sanctuaryWall
            for y in 1...3 {
                cells[CellPosition(x: x, y: y)] = .solid
            }
        }
        cells[CellPosition(x: 40, y: 20)] = .solid
        cells[CellPosition(x: 41, y: 20)] = .empty
        return cells
    }

    func testStampedCellsEqualInput() throws {
        let cells = inertCells()
        let run = try CaveRun.authored(seed: 7, width: 64, height: 32, cells: cells, playerPosition: player)
        let snapshot = run.simulation.snapshot
        for y in 0..<32 {
            for x in 0..<64 {
                let position = CellPosition(x: x, y: y)
                XCTAssertEqual(try snapshot.material(at: position), cells[position] ?? .empty, "cell \(position)")
            }
        }
        XCTAssertEqual(run.world.cells.count, 64 * 4 + 1, "empty input cells are not stored")
        XCTAssertNil(run.world.cells[CellPosition(x: 41, y: 20)])
    }

    func testAuthoredRunStartsAtTickOneWithNoGeneratedContent() throws {
        let run = try CaveRun.authored(seed: 7, width: 64, height: 32, cells: inertCells(), playerPosition: player)
        XCTAssertEqual(run.currentTick, 1)
        XCTAssertEqual(run.runStartTick, 1)
        XCTAssertTrue(run.creatures.isEmpty)
        XCTAssertTrue(run.biomeHazards.isEmpty)
        XCTAssertEqual(run.wands, [Wand()])
        XCTAssertEqual(run.outcome, .playing)
        XCTAssertEqual(run.health, run.maxHealth)
        XCTAssertEqual(run.character.position, player)
        XCTAssertEqual(run.world.spawn, player)
        XCTAssertEqual(run.world.extents, CaveWorldExtents(minX: 0, maxX: 63, minY: 0, maxY: 31))
        XCTAssertEqual(run.size, CaveWorldSize(width: 64, height: 32))
        let goal = run.world.goal
        XCTAssertFalse((0..<64).contains(goal.x) && (0..<32).contains(goal.y), "goal \(goal) must be outside the world")
    }

    func testSizeOutsideRangeThrowsInsteadOfClamping() {
        for (width, height) in [(7, 32), (64, 7), (1025, 32), (64, 1025)] {
            XCTAssertThrowsError(try CaveRun.authored(seed: 1, width: width, height: height, cells: [:],
                                                      playerPosition: player), "\(width)x\(height)") { error in
                XCTAssertEqual(error as? SimulationError, .worldGenerationFailed)
            }
        }
        XCTAssertNoThrow(try CaveRun.authored(seed: 1, width: 8, height: 1024, cells: [:],
                                              playerPosition: CellPosition(x: 0, y: 0)))
    }

    func testCellOutsideWorldThrows() {
        for outside in [CellPosition(x: -1, y: 5), CellPosition(x: 64, y: 5), CellPosition(x: 5, y: -1), CellPosition(x: 5, y: 32)] {
            var cells = inertCells()
            cells[outside] = .solid
            XCTAssertThrowsError(try CaveRun.authored(seed: 1, width: 64, height: 32, cells: cells,
                                                      playerPosition: player)) { error in
                XCTAssertEqual(error as? SimulationError, .positionOutOfBounds(outside))
            }
        }
        var cells = inertCells()
        cells[CellPosition(x: -5, y: -5)] = .empty
        XCTAssertNoThrow(try CaveRun.authored(seed: 1, width: 64, height: 32, cells: cells, playerPosition: player),
                         "an empty cell is not stamped, so its position is not checked")
    }

    func testPlayerBodyOutsideWorldThrows() {
        // The top right position at which the whole body is still inside.
        let last = CellPosition(x: 64 - FixtureCharacter.width, y: 32 - FixtureCharacter.height)
        let outside = [CellPosition(x: -1, y: 4), CellPosition(x: last.x + 1, y: 4), CellPosition(x: 10, y: -1),
                       CellPosition(x: 10, y: last.y + 1), CellPosition(x: Int.max, y: Int.max)]
        for position in outside {
            XCTAssertThrowsError(try CaveRun.authored(seed: 1, width: 64, height: 32, cells: [:],
                                                      playerPosition: position)) { error in
                XCTAssertEqual(error as? SimulationError, .positionOutOfBounds(position))
            }
        }
        XCTAssertNoThrow(try CaveRun.authored(seed: 1, width: 64, height: 32, cells: [:],
                                              playerPosition: last))
    }

    func testSameInputSameDigest() throws {
        var cells = inertCells()
        for x in 20..<30 { cells[CellPosition(x: x, y: 12)] = .water }
        cells[CellPosition(x: 25, y: 14)] = .sand
        var first = try CaveRun.authored(seed: 3, width: 64, height: 32, cells: cells, playerPosition: player)
        var second = try CaveRun.authored(seed: 3, width: 64, height: 32, cells: cells, playerPosition: player)
        XCTAssertEqual(first.sessionDigest, second.sessionDigest)
        for _ in 0..<30 {
            try first.advance(horizontal: 1, jump: false)
            try second.advance(horizontal: 1, jump: false)
        }
        XCTAssertEqual(first.sessionDigest, second.sessionDigest)
        XCTAssertEqual(first.character, second.character)
    }

    /// `makeSaveState` encodes an authored run, but restoring it is rejected:
    /// the restore path regenerates the world and the metadata cannot match.
    func testRestoreRejectsAuthoredRun() throws {
        var run = try CaveRun.authored(seed: 1, width: 128, height: 64, cells: inertCells(), playerPosition: player)
        for _ in 0..<5 { try run.advance(horizontal: 0, jump: false) }
        let wandRuntime = run.wands.indices.map { _ in
            WandController.WandRuntimeState(
                manaCurrent: 100, cooldowns: Array(repeating: 0, count: 4),
                castState: .idle, nextSlotIndex: 0, rngState: 42,
                modifierQueue: [], pendingAimOffsets: []
            )
        }
        let state = try XCTUnwrap(run.makeSaveState(wandRuntime: wandRuntime))
        XCTAssertThrowsError(try CaveRun.restore(from: state)) { error in
            guard case SaveError.worldMetadataMismatch = error else {
                XCTFail("Expected worldMetadataMismatch got \(error)")
                return
            }
        }
    }
}
