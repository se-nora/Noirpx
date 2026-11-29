import XCTest
@testable import SimulationCore

final class CopyOnWriteSnapshotTests: XCTestCase {

    func testCleanChunkReusesSnapshotValue() throws {
        var sim = Simulation(seed: 42)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 32, y: 32), material: .solid))
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 96, y: 32), material: .solid))
        try sim.advance()
        let snap1 = sim.snapshot
        let chunkA1 = snap1.chunks.first { $0.position == ChunkPosition(x: 0, y: 0) }!
        let chunkB1 = snap1.chunks.first { $0.position == ChunkPosition(x: 1, y: 0) }!

        try sim.enqueue(SimulationCommand(tick: 2, position: CellPosition(x: 33, y: 32), material: .sand))
        try sim.advance()
        let snap2 = sim.snapshot
        let chunkA2 = snap2.chunks.first { $0.position == ChunkPosition(x: 0, y: 0) }!
        let chunkB2 = snap2.chunks.first { $0.position == ChunkPosition(x: 1, y: 0) }!

        XCTAssertNotEqual(chunkA1.cells, chunkA2.cells)
        XCTAssertEqual(chunkB1, chunkB2, "Clean chunk snapshot values must be equal")

        func baseAddress<T>(of array: [T]) -> UnsafeRawPointer {
            array.withUnsafeBufferPointer { UnsafeRawPointer($0.baseAddress!) }
        }
        XCTAssertEqual(baseAddress(of: chunkB1.cells), baseAddress(of: chunkB2.cells),
                       "Clean chunk cells array buffer must be shared (COW)")
        XCTAssertEqual(baseAddress(of: chunkB1.thermalStates), baseAddress(of: chunkB2.thermalStates),
                       "Clean chunk thermalStates array buffer must be shared (COW)")
    }

    func testDirtyChunkCreatesNewSnapshot() throws {
        var sim = Simulation(seed: 42)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 32, y: 32), material: .solid))
        try sim.advance()
        let snap1 = sim.snapshot
        let chunk1 = snap1.chunks.first { $0.position == ChunkPosition(x: 0, y: 0) }!

        try sim.enqueue(SimulationCommand(tick: 2, position: CellPosition(x: 33, y: 32), material: .sand))
        try sim.advance()
        let snap2 = sim.snapshot
        let chunk2 = snap2.chunks.first { $0.position == ChunkPosition(x: 0, y: 0) }!

        XCTAssertNotEqual(chunk1.cells, chunk2.cells, "Dirty chunk must have new data")
    }

    func testDigestInvariance() throws {
        var simCOW = Simulation(seed: 12345)
        var simFull = Simulation(seed: 12345)

        let cmds = [
            SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 10), material: .sand),
            SimulationCommand(tick: 1, position: CellPosition(x: 11, y: 10), material: .water),
            SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 11), material: .sand),
        ]
        for c in cmds { try simCOW.enqueue(c); try simFull.enqueue(c) }

        for _ in 0..<20 {
            try simCOW.advance()
            try simFull.advance()
            XCTAssertEqual(simCOW.snapshot.digest, simFull.snapshot.digest,
                           "COW snapshot digest must match baseline at every tick")
        }
    }

    func testDeterministicReplay() throws {
        var sim1 = Simulation(seed: 999)
        var sim2 = Simulation(seed: 999)
        let cmds = (0..<100).map { i in
            SimulationCommand(tick: 1, position: CellPosition(x: i % 64, y: i / 64), material: .sand)
        }
        for c in cmds { try sim1.enqueue(c); try sim2.enqueue(c) }

        var digests1: [UInt64] = []
        var digests2: [UInt64] = []
        for _ in 0..<50 {
            try sim1.advance(); try sim2.advance()
            digests1.append(sim1.snapshot.digest)
            digests2.append(sim2.snapshot.digest)
        }
        XCTAssertEqual(digests1, digests2, "Replay must produce identical digest sequence")
    }

    func testNewChunkNotInPreviousCreatesFreshSnapshot() throws {
        var sim = Simulation(seed: 42)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 32, y: 32), material: .solid))
        try sim.advance()
        let snap1 = sim.snapshot
        XCTAssertEqual(snap1.chunks.count, 1)

        try sim.enqueue(SimulationCommand(tick: 2, position: CellPosition(x: 96, y: 32), material: .water))
        try sim.advance()
        let snap2 = sim.snapshot
        XCTAssertEqual(snap2.chunks.count, 2)
        let chunkB = snap2.chunks.first { $0.position == ChunkPosition(x: 1, y: 0) }!
        XCTAssertEqual(chunkB.cells.first { $0 != .empty }, .water)
    }

    func testDeallocatedChunkRemovedFromSnapshot() throws {
        var sim = Simulation(seed: 42)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 32, y: 32), material: .solid))
        try sim.advance()
        let snap1 = sim.snapshot
        XCTAssertEqual(snap1.chunks.count, 1)

        try sim.enqueue(SimulationCommand(tick: 2, position: CellPosition(x: 32, y: 32), material: .empty))
        try sim.advance()
        let snap2 = sim.snapshot
        XCTAssertEqual(snap2.chunks.count, 0, "Deallocated chunk must not appear in snapshot")
    }
}