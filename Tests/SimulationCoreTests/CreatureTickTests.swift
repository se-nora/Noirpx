import XCTest
@testable import SimulationCore

/// The cell views of the shared creature step: a streamed world hides and
/// protects cells outside its resident chunks; a cave shows and accepts all.
final class CreatureTickTests: XCTestCase {
    private let worldRect = ChunkRegion(x: 0...3, y: -4 ... -1)
    private let resident = ChunkPosition(x: 1, y: -2)
    private let outside = ChunkPosition(x: 2, y: -2)

    /// A gated simulation with `resident` installed, solid at local (5, 40).
    private func gatedSimulation() throws -> Simulation {
        var simulation = try Simulation(seed: 7, streamingWorldRect: worldRect, workers: 1)
        var cells = [Material](repeating: .empty, count: 4_096)
        var thermal = [ThermalCellState](repeating: .zero, count: 4_096)
        cells[40 * 64 + 5] = .solid
        for index in 0..<4_096 {
            thermal[index] = MaterialBehavior.forMaterial(cells[index]).initialThermalState(mode: .deterministic)
        }
        try simulation.installResidentChunk(ChunkSnapshot(position: resident, cells: cells, thermalStates: thermal),
                                            externallyModified: false)
        return simulation
    }

    private func cell(_ chunk: ChunkPosition, _ localX: Int, _ localY: Int) -> CellPosition {
        CellPosition(x: chunk.x * 64 + localX, y: chunk.y * 64 + localY)
    }

    func testStreamedCellsHideAndRefuseNonResidentCells() throws {
        let simulation = try gatedSimulation()
        let cells = StreamedCreatureCells()
        XCTAssertEqual(cells.material(at: cell(outside, 5, 40), in: simulation), .sanctuaryWall)
        XCTAssertFalse(cells.acceptsWrite(at: cell(outside, 5, 40), in: simulation))
    }

    func testStreamedCellsReadAndAcceptResidentCells() throws {
        let simulation = try gatedSimulation()
        let cells = StreamedCreatureCells()
        XCTAssertEqual(cells.material(at: cell(resident, 5, 40), in: simulation), .solid)
        XCTAssertEqual(cells.material(at: cell(resident, 6, 40), in: simulation), .empty)
        XCTAssertTrue(cells.acceptsWrite(at: cell(resident, 6, 40), in: simulation))
    }

    func testCaveCellsReadGameplayMaterialAndAcceptEveryWrite() throws {
        let simulation = try gatedSimulation()
        let cells = CaveCreatureCells()
        XCTAssertEqual(cells.material(at: cell(resident, 5, 40), in: simulation), .solid)
        XCTAssertEqual(cells.material(at: cell(outside, 5, 40), in: simulation), .empty)
        XCTAssertTrue(cells.acceptsWrite(at: cell(outside, 5, 40), in: simulation))
    }
}
