import WorldTestSupport
import XCTest
@testable import SimulationCore

/// The modified-chunk store's bound: its byte figure, the revert rule
/// (farthest from the focus chunk, earliest stored on a tie) and the order.
final class ModifiedChunkStoreBoundTests: XCTestCase {
    private let focusChunk = ChunkPosition(x: 128, y: -256)

    /// One set of all-empty buffers shared by every synthetic chunk, so a
    /// store at the shipped bound allocates one chunk's worth of memory.
    private let sharedCells = COWArray([Material](repeating: .empty, count: SimulationGrid.cellCount))
    private let sharedThermal = COWArray([ThermalCellState](repeating: .zero, count: SimulationGrid.cellCount))
    private let sharedVelocity = COWArray([Int32](repeating: 0, count: SimulationGrid.cellCount))
    private let sharedRemainder = COWArray([Int32](repeating: 0, count: SimulationGrid.cellCount))

    private func chunk(_ position: ChunkPosition) -> ChunkSnapshot {
        ChunkSnapshot(position: position, cells: sharedCells, thermalStates: sharedThermal,
                      velocityYQ8: sharedVelocity, travelRemainderQ8: sharedRemainder)
    }

    /// `count` distinct positions within Chebyshev distance 32 of the focus
    /// chunk, row by row.
    private func nearPositions(_ count: Int) -> [ChunkPosition] {
        (0..<count).map { ChunkPosition(x: focusChunk.x - 32 + $0 % 64, y: focusChunk.y - 16 + $0 / 64) }
    }

    func testBytesPerStoredChunkMatchesStrides() {
        let content = StreamedWorldGenerator(seed: DailyWorld.seed).simulationChunkContent(at: focusChunk)
        let bufferBytes = content.cells.count * MemoryLayout<Material>.stride
            + content.thermalStates.count * MemoryLayout<ThermalCellState>.stride
            + content.velocityYQ8.count * MemoryLayout<Int32>.stride
            + content.travelRemainderQ8.count * MemoryLayout<Int32>.stride
        XCTAssertEqual(ModifiedChunkStore.bytesPerStoredChunk, bufferBytes)
        XCTAssertEqual(ModifiedChunkStore.bytesPerStoredChunk, 86_016)
        XCTAssertEqual(ModifiedChunkStore.maximumPayloadBytes, 176_160_768)
        XCTAssertLessThanOrEqual(ModifiedChunkStore.maximumPayloadBytes, 168 * 1_024 * 1_024)
        XCTAssertEqual(ModifiedChunkStore().bound, ModifiedChunkStore.shippedBound)
    }

    func testFillToShippedBoundRevertsNothing() {
        var store = ModifiedChunkStore()
        let positions = nearPositions(ModifiedChunkStore.shippedBound)
        XCTAssertEqual(Set(positions).count, ModifiedChunkStore.shippedBound)
        for position in positions {
            store.insert(chunk(position))
        }
        XCTAssertEqual(store.revertOverflow(focusChunk: focusChunk), [])
        XCTAssertEqual(store.count, 2_048)
        XCTAssertEqual(store.revertedCount, 0)
        XCTAssertEqual(store.order, positions)
        XCTAssertEqual(store.storedPayloadBytes, ModifiedChunkStore.maximumPayloadBytes)
    }

    func testOnePastBoundRevertsFarthestEarliestOnTie() {
        var store = ModifiedChunkStore()
        var near = nearPositions(ModifiedChunkStore.shippedBound - 1)
        // Two chunks at the same, greatest distance 100 on either side.
        let earlierFar = ChunkPosition(x: focusChunk.x - 100, y: focusChunk.y)
        let laterFar = ChunkPosition(x: focusChunk.x + 100, y: focusChunk.y)
        near.insert(laterFar, at: 100)
        near.insert(earlierFar, at: 5)
        for position in near {
            store.insert(chunk(position))
        }
        XCTAssertEqual(store.count, ModifiedChunkStore.shippedBound + 1)

        XCTAssertEqual(store.revertOverflow(focusChunk: focusChunk), [earlierFar])
        XCTAssertEqual(store.count, ModifiedChunkStore.shippedBound)
        XCTAssertEqual(store.revertedCount, 1)
        XCTAssertNil(store.chunk(at: earlierFar))
        XCTAssertNotNil(store.chunk(at: laterFar))
        XCTAssertEqual(store.order, near.filter { $0 != earlierFar })
        XCTAssertLessThanOrEqual(store.storedPayloadBytes, ModifiedChunkStore.maximumPayloadBytes)
    }

    func testRevertOrderOverSeveralOverflows() {
        var store = ModifiedChunkStore(bound: 2)
        let a = ChunkPosition(x: focusChunk.x + 1, y: focusChunk.y)
        let b = ChunkPosition(x: focusChunk.x, y: focusChunk.y - 5)
        let c = ChunkPosition(x: focusChunk.x - 3, y: focusChunk.y)
        let d = ChunkPosition(x: focusChunk.x + 5, y: focusChunk.y + 5)
        let e = ChunkPosition(x: focusChunk.x + 2, y: focusChunk.y)
        for position in [a, b, c, d, e] {
            store.insert(chunk(position))
        }
        // Distances a 1, b 5, c 3, d 5, e 2: b before d on the tie, then c.
        XCTAssertEqual(store.revertOverflow(focusChunk: focusChunk), [b, d, c])
        XCTAssertEqual(store.order, [a, e])
        XCTAssertEqual(store.revertedCount, 3)

        // A later overflow measures from the new focus and keeps counting.
        store.insert(chunk(b))
        XCTAssertEqual(store.revertOverflow(focusChunk: b), [a])
        XCTAssertEqual(store.order, [e, b])
        XCTAssertEqual(store.revertedCount, 4)
        XCTAssertEqual(store.revertOverflow(focusChunk: b), [], "within the bound nothing reverts")
    }

    func testReinsertMovesChunkToNewest() throws {
        var store = ModifiedChunkStore(bound: 2)
        let a = ChunkPosition(x: focusChunk.x + 4, y: focusChunk.y)
        let b = ChunkPosition(x: focusChunk.x - 4, y: focusChunk.y)
        let c = ChunkPosition(x: focusChunk.x, y: focusChunk.y + 4)
        for position in [a, b, c] {
            store.insert(chunk(position))
        }
        let removed = try XCTUnwrap(store.remove(at: a))
        XCTAssertEqual(store.order, [b, c])
        store.insert(removed)
        XCTAssertEqual(store.order, [b, c, a])
        XCTAssertNil(store.remove(at: ChunkPosition(x: 0, y: -1)), "an unstored position removes nothing")
        // All three tie, so the earliest stored, now b, reverts.
        XCTAssertEqual(store.revertOverflow(focusChunk: focusChunk), [b])
        XCTAssertEqual(store.order, [c, a])
    }

    func testRevertedCountSaturates() {
        let positions = [ChunkPosition(x: 1, y: -1), ChunkPosition(x: 2, y: -1)]
        var store = ModifiedChunkStore(bound: 1, ordered: [chunk(positions[0])], revertedCount: Int.max)
        store.insert(chunk(positions[1]))
        XCTAssertEqual(store.revertOverflow(focusChunk: positions[1]), [positions[0]])
        XCTAssertEqual(store.revertedCount, Int.max)
        XCTAssertEqual(store.order, [positions[1]])
    }
}
