/// Accumulates one tick's liquid moves per destination chunk and turns them
/// into the published flow field.
///
/// Chunks inside `worldRect` find their sum through a slot index (one `Int32`
/// per world-rect slot, allocated on the first move) into compact `sums` and
/// `positions`; chunks outside it use a dictionary. Integer sums do not depend
/// on the order of `add` calls, so the field does not depend on how phased
/// workers split the moves.
struct ChunkFlowRecorder {
    let worldRect: ChunkRegion
    /// Index into `sums` per world-rect slot, -1 for none; empty until the
    /// first move inside the rect.
    private var slotIndex: [Int32] = []
    private var sums: [FlowSum] = []
    private var positions: [ChunkPosition] = []
    private var overflow: [ChunkPosition: FlowSum] = [:]

    init(worldRect: ChunkRegion) {
        self.worldRect = worldRect
    }

    /// Records one move of (`dx`, `dy`) whole cells credited to `chunk`.
    mutating func add(dx: Int, dy: Int, at chunk: ChunkPosition) {
        add(FlowSum(dx: dx, dy: dy, count: 1), at: chunk)
    }

    /// Adds a partial total, such as a phased worker's, to `chunk`.
    mutating func add(_ sum: FlowSum, at chunk: ChunkPosition) {
        guard worldRect.contains(chunk) else {
            overflow[chunk, default: FlowSum()].add(sum)
            return
        }
        let slot = (chunk.y - worldRect.y.lowerBound) * worldRect.width + (chunk.x - worldRect.x.lowerBound)
        if slotIndex.isEmpty {
            slotIndex = [Int32](repeating: -1, count: worldRect.chunkCount)
        }
        let index = slotIndex[slot]
        if index >= 0 {
            sums[Int(index)].add(sum)
        } else {
            slotIndex[slot] = Int32(sums.count)
            sums.append(sum)
            positions.append(chunk)
        }
    }

    /// The mean flow of every chunk with at least one move, sorted by
    /// (chunkY, chunkX), and clears the recorder for the next tick.
    mutating func finish() -> [ChunkFlowVelocity] {
        var flows: [ChunkFlowVelocity] = []
        flows.reserveCapacity(positions.count + overflow.count)
        for (position, sum) in zip(positions, sums) {
            flows.append(ChunkFlowVelocity(position: position, velocity: sum.velocity))
            let slot = (position.y - worldRect.y.lowerBound) * worldRect.width
                + (position.x - worldRect.x.lowerBound)
            slotIndex[slot] = -1
        }
        for (position, sum) in overflow {
            flows.append(ChunkFlowVelocity(position: position, velocity: sum.velocity))
        }
        positions.removeAll(keepingCapacity: true)
        sums.removeAll(keepingCapacity: true)
        overflow.removeAll()
        flows.sort { ($0.position.y, $0.position.x) < ($1.position.y, $1.position.x) }
        return flows
    }
}
