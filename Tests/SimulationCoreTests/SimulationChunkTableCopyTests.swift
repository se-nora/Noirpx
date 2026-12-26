import XCTest
@testable import SimulationCore

/// A copied `Simulation` takes its own chunk storage before its first write:
/// chunks allocated or deallocated afterwards never appear in, or vanish from,
/// the other copy. `SimulationCopyIndependenceTests` covers chunk contents and
/// the snapshot cache.
final class SimulationChunkTableCopyTests: XCTestCase {
    /// Mid-way up chunk (1, 0), which does not exist until the command applies.
    private let cell = CellPosition(x: 96, y: 32)

    private func pendingSand() throws -> Simulation {
        var simulation = Simulation(seed: 1)
        try simulation.enqueue(SimulationCommand(tick: 1, position: cell, material: .sand))
        return simulation
    }

    private func assertUntouched(_ simulation: Simulation, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(simulation.snapshot.fullChunks.isEmpty, file: file, line: line)
        XCTAssertTrue(simulation.verifyAllocatedIndex(), file: file, line: line)
    }

    func testCopyTakenBeforeAdvanceDoesNotSeeNewChunks() throws {
        var original = try pendingSand()
        let copy = original
        try original.advance()
        XCTAssertFalse(original.snapshot.fullChunks.isEmpty)
        assertUntouched(copy)
    }

    func testAdvancingTheCopyLeavesTheOriginalWithoutNewChunks() throws {
        let original = try pendingSand()
        var copy = original
        try copy.advance()
        XCTAssertFalse(copy.snapshot.fullChunks.isEmpty)
        assertUntouched(original)
    }

    func testCopyKeepsAChunkTheOriginalDeallocates() throws {
        var original = try pendingSand()
        try original.advance()
        let copy = original
        let occupied = copy.snapshot.fullChunks.map(\.position)
        XCTAssertFalse(occupied.isEmpty)

        // Erase every grain so the original drops all of its chunks.
        for position in occupied {
            for y in 0..<SimulationGrid.chunkSize {
                for x in 0..<SimulationGrid.chunkSize {
                    let target = CellPosition(x: position.x * SimulationGrid.chunkSize + x,
                                              y: position.y * SimulationGrid.chunkSize + y)
                    guard original.material(at: target) != .empty else { continue }
                    try original.enqueue(SimulationCommand(tick: 2, position: target, material: .empty))
                }
            }
        }
        try original.advance()

        XCTAssertTrue(original.snapshot.fullChunks.isEmpty)
        XCTAssertTrue(original.verifyAllocatedIndex())
        XCTAssertEqual(copy.snapshot.fullChunks.map(\.position), occupied)
        XCTAssertTrue(copy.verifyAllocatedIndex())
    }
}
