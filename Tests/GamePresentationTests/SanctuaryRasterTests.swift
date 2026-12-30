import WorldTestSupport
import XCTest
@testable import GamePresentation
@testable import SimulationCore

final class SanctuaryRasterTests: XCTestCase {
    func testSanctuaryWorldRasterizesAllChunks() {
        let gen = SanctuaryWorldGenerator(seed: DailyWorld.seed, level: 1, width: 256, height: 128)
        let world = gen.generate()

        // CaveWorld stores cells as [CellPosition: Material] (sparse dict).
        // Bucket into Simulation.chunkWidth×Simulation.chunkWidth ChunkSnapshot arrays
        // for SimulationSnapshot init. SanctuaryWorldGenerator's default 256×128
        // layout has positive coordinates so truncation is correct.
        let C = Simulation.chunkWidth
        var chunkCells: [ChunkPosition: [Material]] = [:]
        var chunkThermal: [ChunkPosition: [ThermalCellState]] = [:]
        for (cellPos, material) in world.cells {
            let chunkPos = ChunkPosition(x: cellPos.x / C, y: cellPos.y / C)
            let localIdx = (cellPos.y % C) * C + (cellPos.x % C)
            if chunkCells[chunkPos] == nil {
                chunkCells[chunkPos] = [Material](repeating: .empty, count: C*C)
                chunkThermal[chunkPos] = [ThermalCellState](repeating: .zero, count: C*C)
            }
            chunkCells[chunkPos]![localIdx] = material
        }
        var chunks: [ChunkSnapshot] = []
        for (pos, cells) in chunkCells {
            chunks.append(ChunkSnapshot(position: pos, cells: cells, thermalStates: chunkThermal[pos]!))
        }
        let snapshot = SimulationSnapshot(
            tick: 0, seed: 1, randomState: 1,
            chunks: chunks,
            blastFlash: BlastFlash(cells: [], tick: 0),
            projectiles: [], debris: [], rigidBodies: []
        )

        for chunk in snapshot.fullChunks {
            // This must not trap for sanctuaryWall (material 16)
            let pixels = FixturePixels.rasterizeChunk(chunk: chunk, frame: 0)
            XCTAssertEqual(pixels.count, 64*64*4)
        }
        // Note: SanctuaryWorldGenerator emits only .sanctuaryWall (16) and .empty (0).
        // .crystal (17) is NOT present in this world; its coverage comes from the matrix test.
    }
}