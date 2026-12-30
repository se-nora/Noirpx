import WorldTestSupport
import XCTest
@testable import SimulationCore

/// `Simulation`'s sparse allocated-slot index equals the set of non-nil slots
/// of its chunk table after every path that allocates or deallocates a chunk.
final class AllocatedSlotIndexTests: XCTestCase {
    private func enqueue(_ material: Material, _ cells: [CellPosition], tick: UInt64 = 1,
                         into simulation: inout Simulation) throws {
        for cell in cells {
            try simulation.enqueue(SimulationCommand(tick: tick, position: cell, material: material))
        }
    }

    func testIndexAfterScanAllocAndDealloc() throws {
        var simulation = Simulation(seed: 11)
        XCTAssertTrue(simulation.verifyAllocatedIndex())
        // One grain at the bottom of chunk (0, 0): it falls out, emptying it.
        try enqueue(.sand, [CellPosition(x: 5, y: 0)], into: &simulation)
        var sawRemoval = false
        for _ in 0..<12 {
            try simulation.advance()
            XCTAssertTrue(simulation.verifyAllocatedIndex())
            sawRemoval = sawRemoval || simulation.currentRemovedChunks.contains(ChunkPosition(x: 0, y: 0))
        }
        XCTAssertTrue(sawRemoval, "the grain's first chunk must deallocate")
        XCTAssertEqual(simulation.allocatedChunkCount, 1)
    }

    func testIndexAfterPhasedCommit() throws {
        var simulation = Simulation(seed: 77, schedule: try .phased(workers: 2))
        // Grains on chunk corners fall into provisional chunks and leave
        // their writable chunks empty.
        let grains = [-2, 0, 2].flatMap { chunkX in
            [-2, 0].map { chunkY in CellPosition(x: chunkX * 64, y: chunkY * 64) }
        }
        try enqueue(.sand, grains, into: &simulation)
        var sawRemoval = false
        var sawProvisional = false
        for _ in 0..<6 {
            try simulation.advance()
            XCTAssertTrue(simulation.verifyAllocatedIndex())
            sawRemoval = sawRemoval || !simulation.currentRemovedChunks.isEmpty
            sawProvisional = sawProvisional || simulation.phasedDiagnostics.provisionalEntryCount > 0
        }
        XCTAssertTrue(sawRemoval, "a writable chunk must deallocate")
        XCTAssertTrue(sawProvisional, "a provisional chunk must be committed")
        XCTAssertEqual(simulation.allocatedChunkCount, simulation.snapshot.chunks.fullKeys.count)
    }

    private func savedCaveRun() throws -> (simulation: Simulation, bytes: [UInt8]) {
        var saved = Simulation(seed: 3)
        let cells = (0..<4).flatMap { x in (0..<4).map { CellPosition(x: x * 70, y: $0 * 70) } }
        try enqueue(.solid, cells, into: &saved)
        try saved.advance()
        let bytes = try saved.encodedCaveRun(digest: saved.snapshot.digest, characterPosition: CellPosition(x: 0, y: 8),
                                             characterGrounded: true, characterVerticalVelocity: 0,
                                             characterVerticalRemainder: 0)
        return (saved, bytes)
    }

    func testIndexAfterLoadCaveRun() throws {
        let (saved, bytes) = try savedCaveRun()
        var loaded = Simulation(seed: 3)
        try enqueue(.sand, [CellPosition(x: -300, y: -300)], into: &loaded)
        try loaded.advance()
        try loaded.loadCaveRun(from: bytes)
        XCTAssertTrue(loaded.verifyAllocatedIndex())
        XCTAssertEqual(loaded.allocatedChunkCount, saved.allocatedChunkCount)
        XCTAssertEqual(loaded.snapshot.digest, saved.snapshot.digest)
    }

    func testIndexAfterLoadRunSaveState() throws {
        let run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let codec = SaveCodec()
        let state = try codec.decodeRun(try codec.encodeRun(run))
        var simulation = Simulation(seed: 9)
        try simulation.loadRunSaveState(state)
        XCTAssertTrue(simulation.verifyAllocatedIndex())
        XCTAssertEqual(simulation.allocatedChunkCount, run.simulation.allocatedChunkCount)
        XCTAssertGreaterThan(simulation.allocatedChunkCount, 0)
    }

    func testIndexAfterRestoringInit() throws {
        let cells = [Material](repeating: .solid, count: 4_096)
        let thermal = [ThermalCellState](repeating: .zero, count: 4_096)
        let simulation = Simulation(
            seed: 1, tick: 4, randomState: 9, worldRect: ChunkRegion(x: -8...7, y: -8...7),
            chunks: [ChunkPosition(x: 0, y: 0): (cells, thermal), ChunkPosition(x: -3, y: 5): (cells, thermal),
                     ChunkPosition(x: 40, y: 40): (cells, thermal)],
            commands: [:])
        XCTAssertTrue(simulation.verifyAllocatedIndex())
        XCTAssertEqual(simulation.allocatedChunkCount, 3, "two slots plus one overflow chunk")
    }

    /// Reduced versions of the default scenes (a sand column across a chunk
    /// row, an oil-over-water pool across chunk columns, a Cave Run), checked
    /// every tick from this file so the pinned regression files stay unchanged.
    func testIndexEveryTickInExistingScenes() throws {
        var avalanche = Simulation(seed: 1001)
        try enqueue(.sand, (-16..<48).flatMap { y in (0..<16).map { CellPosition(x: $0, y: y) } }, into: &avalanche)
        var pool = Simulation(seed: 1002)
        try enqueue(.oil, (-24 ..< -16).flatMap { y in (-32..<32).map { CellPosition(x: $0, y: y) } }, into: &pool)
        try enqueue(.water, (-16..<0).flatMap { y in (-32..<32).map { CellPosition(x: $0, y: y) } }, into: &pool)
        for _ in 0..<40 {
            try avalanche.advance()
            try pool.advance()
            XCTAssertTrue(avalanche.verifyAllocatedIndex())
            XCTAssertTrue(pool.verifyAllocatedIndex())
        }
        var cave = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        for tick in 0..<20 {
            try cave.advance(horizontal: tick % 3 - 1, jump: tick % 7 == 0)
            XCTAssertTrue(cave.simulation.verifyAllocatedIndex())
        }
    }

    func testIndexAfterInstallAndRemove() throws {
        var simulation = try Simulation(seed: 5, streamingWorldRect: ChunkRegion(x: 0...3, y: -4 ... -1), workers: 1)
        let generator = StreamedWorldGenerator(seed: DailyWorld.seed)
        var installed: [ChunkPosition] = []
        for position in [ChunkPosition(x: 0, y: -1), ChunkPosition(x: 3, y: -4), ChunkPosition(x: 1, y: -2)] {
            try simulation.installResidentChunk(generator.simulationChunkContent(at: position), externallyModified: false)
            installed.append(position)
            XCTAssertTrue(simulation.verifyAllocatedIndex())
        }
        XCTAssertEqual(simulation.allocatedChunkCount, 3)
        _ = try simulation.removeResidentChunk(at: ChunkPosition(x: 3, y: -4))
        XCTAssertTrue(simulation.verifyAllocatedIndex())
        XCTAssertEqual(simulation.allocatedChunkCount, 2)
        try simulation.advance(activeChunks: ChunkRegion(x: 0...0, y: -1 ... -1))
        XCTAssertTrue(simulation.verifyAllocatedIndex())
    }
}
