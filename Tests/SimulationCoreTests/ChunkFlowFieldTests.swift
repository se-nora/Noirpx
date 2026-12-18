import XCTest
@testable import SimulationCore

/// The per-chunk liquid flow field: which moves it records, how it averages
/// them, where it credits them, and when it is published and cleared.
final class ChunkFlowFieldTests: XCTestCase {
    private static let liquids: [Material] = [.water, .oil, .lava, .acid, .blood, .slime, .magicLiquid]

    // MARK: - Recording single cells

    func testSingleFallingWaterCellIsTheOnlyFlowInItsDestinationChunk() throws {
        var simulation = Simulation(seed: 31)
        let start = CellPosition(x: 10, y: 20)
        try simulation.enqueue(SimulationCommand(tick: 1, position: start, material: .water))
        let moves = try followSingleCell(.water, from: start, in: &simulation, ticks: 6, recorded: true)
        XCTAssertFalse(moves.isEmpty, "the water cell must fall")
        XCTAssertTrue(moves.allSatisfy { $0.to.y < $0.from.y }, "a free water cell falls")
    }

    func testWaterCellInAOneCellCorridorFlowsSideways() throws {
        var simulation = Simulation(seed: 32)
        for x in -16..<48 {
            try simulation.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: -1), material: .solid))
            try simulation.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: 1), material: .solid))
        }
        let start = CellPosition(x: 10, y: 0)
        try simulation.enqueue(SimulationCommand(tick: 1, position: start, material: .water))
        let moves = try followSingleCell(.water, from: start, in: &simulation, ticks: 10, recorded: true)
        XCTAssertFalse(moves.isEmpty, "the water cell must spread along the corridor")
        XCTAssertTrue(moves.allSatisfy { $0.to.y == $0.from.y && $0.to.x != $0.from.x }, "moves are sideways")
    }

    /// Two pools on a floor, back to back against a wall at x = -1 and 0: the
    /// one in chunk x 0 can only spread right, the one in chunk x -1 only left,
    /// so their chunks' flows point that way.
    func testSpreadingPoolsFlowAwayFromTheirWall() throws {
        var simulation = Simulation(seed: 33)
        for x in -64..<64 {
            try simulation.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: -1), material: .solid))
        }
        for y in 0..<8 {
            for x in -1...0 {
                try simulation.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: y), material: .solid))
            }
        }
        for y in 0..<4 {
            for x in Array(-17 ..< -1) + Array(1..<17) {
                try simulation.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: y), material: .water))
            }
        }
        let left = ChunkPosition(x: -1, y: 0)
        let right = ChunkPosition(x: 0, y: 0)
        var leftTotal = 0
        var rightTotal = 0
        for _ in 0..<30 {
            try simulation.advance()
            assertSnapshotMatchesChunkFlows(simulation)
            leftTotal += Int(simulation.chunkFlows[left]?.dx ?? 0)
            rightTotal += Int(simulation.chunkFlows[right]?.dx ?? 0)
        }
        XCTAssertLessThan(leftTotal, 0, "the pool in chunk x -1 must flow left")
        XCTAssertGreaterThan(rightTotal, 0, "the pool in chunk x 0 must flow right")
    }

    /// Every liquid's moves are recorded. Magic liquid never moves on its own
    /// (it transmutes a neighbour in place) and no rule displaces it, so it
    /// only shows that a resting liquid publishes nothing.
    func testEveryLiquidIsRecorded() throws {
        for material in Self.liquids {
            XCTAssertTrue(material.isLiquid, "\(material)")
            var simulation = Simulation(seed: 34)
            let start = CellPosition(x: 10, y: 20)
            try simulation.enqueue(SimulationCommand(tick: 1, position: start, material: material))
            let moves = try followSingleCell(material, from: start, in: &simulation, ticks: 10, recorded: true)
            XCTAssertEqual(moves.isEmpty, material == .magicLiquid, "\(material) moves: \(moves)")
        }
    }

    func testSandAndSteamMovesAreNotRecorded() throws {
        for material in [Material.sand, .steam] {
            var simulation = Simulation(seed: 35)
            let start = CellPosition(x: 10, y: 20)
            try simulation.enqueue(SimulationCommand(tick: 1, position: start, material: material))
            let moves = try followSingleCell(material, from: start, in: &simulation, ticks: 6, recorded: false)
            XCTAssertFalse(moves.isEmpty, "\(material) must move")
        }
    }

    func testFireAndPitchPublishNoFlow() throws {
        var simulation = Simulation(seed: 36)
        for x in 0..<8 {
            try simulation.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: 20), material: .pitch))
            try simulation.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: 21), material: .fire))
        }
        for tick in 1...20 {
            try simulation.advance()
            XCTAssertTrue(simulation.chunkFlows.isEmpty, "tick \(tick)")
            XCTAssertTrue(simulation.snapshot.chunkFlows.isEmpty, "tick \(tick)")
        }
    }

    /// A liquid crossing a chunk border is credited to the chunk it lands in.
    func testMoveAcrossAChunkBorderIsCreditedToTheDestinationChunk() throws {
        var simulation = Simulation(seed: 37)
        let start = CellPosition(x: 10, y: 0)
        try simulation.enqueue(SimulationCommand(tick: 1, position: start, material: .water))
        let moves = try followSingleCell(.water, from: start, in: &simulation, ticks: 6, recorded: true)
        guard let first = moves.first else { return XCTFail("the water cell must fall") }
        XCTAssertEqual(first.from, start)
        XCTAssertLessThan(first.to.y, 0, "the first move leaves chunk y 0")
    }

    // MARK: - Steam swap fallback

    /// Steam that cannot push the water above it aside swaps with it; the
    /// only transfer is the steam's, so the water's one-cell drop is not
    /// recorded.
    func testSteamSwapFallbackIsNotRecorded() throws {
        for schedule in try [SimulationSchedule.scan, .phased(workers: 2)] {
            var simulation = Simulation(seed: 123, schedule: schedule)
            let cells: [(CellPosition, Material)] = [
                (CellPosition(x: -1, y: 0), .solid), (CellPosition(x: 1, y: 0), .solid),
                (CellPosition(x: -1, y: 1), .solid), (CellPosition(x: 1, y: 1), .solid),
                (CellPosition(x: -1, y: 2), .solid), (CellPosition(x: 0, y: 2), .solid),
                (CellPosition(x: 1, y: 2), .solid), (CellPosition(x: 0, y: -1), .solid),
                (CellPosition(x: 0, y: 1), .water), (CellPosition(x: 0, y: 0), .steam),
            ]
            for (position, material) in cells {
                try simulation.enqueue(SimulationCommand(tick: 1, position: position, material: material))
            }
            try simulation.advance()
            XCTAssertEqual(simulation.material(at: CellPosition(x: 0, y: 1)), .steam, "\(schedule)")
            XCTAssertEqual(simulation.material(at: CellPosition(x: 0, y: 0)), .water, "\(schedule)")
            XCTAssertTrue(simulation.chunkFlows.isEmpty, "\(schedule)")
            XCTAssertTrue(simulation.snapshot.chunkFlows.isEmpty, "\(schedule)")
        }
    }

    // MARK: - Steam column push

    /// Steam in a one-wide shaft under a water column deeper than the phased
    /// reach, closed at the bottom and sides, one tick after the setup.
    private func advanceSteamUnderWaterColumn(schedule: SimulationSchedule, columnDepth: Int) throws -> Simulation {
        var simulation = Simulation(seed: 123, schedule: schedule)
        var cells: [(CellPosition, Material)] = [
            (CellPosition(x: 0, y: -1), .solid), (CellPosition(x: 0, y: 0), .steam),
        ]
        for y in 0...(columnDepth + 1) {
            cells.append((CellPosition(x: -1, y: y), .solid))
            cells.append((CellPosition(x: 1, y: y), .solid))
        }
        for y in 1...columnDepth {
            cells.append((CellPosition(x: 0, y: y), .water))
        }
        for (position, material) in cells {
            try simulation.enqueue(SimulationCommand(tick: 1, position: position, material: material))
        }
        try simulation.advance()
        return simulation
    }

    /// Under the scan schedule, steam rising into a water column that cannot
    /// move aside moves the water above the steam into the first empty cell
    /// above the column. That one move spans the column depth, is credited to
    /// the chunk of the cell it lands in, and is the only liquid move in the
    /// chunk, so the mean reaches the clamp.
    func testSteamPushingUpAWaterColumnSaturatesTheChunkFlowClampUnderScan() throws {
        let columnDepth = 10
        let simulation = try advanceSteamUnderWaterColumn(schedule: .scan, columnDepth: columnDepth)
        let top = CellPosition(x: 0, y: columnDepth + 1)
        XCTAssertEqual(simulation.material(at: CellPosition(x: 0, y: 1)), .steam)
        XCTAssertEqual(simulation.material(at: top), .water)
        let saturated = FlowVelocity(dx: 0, dy: FlowVelocity.maximumMagnitudeQ8)
        let chunk = ChunkPosition(x: 0, y: 0)
        XCTAssertEqual(simulation.chunkFlows, [chunk: saturated])
        XCTAssertEqual(simulation.snapshot.chunkFlows, [ChunkFlowVelocity(position: chunk, velocity: saturated)])
        XCTAssertEqual(simulation.snapshot.liquidVelocity(at: top), saturated)
    }

    /// Under the phased schedule the steam climb stops at
    /// `PhasedChunkTable.maximumReach` (4 cells), so a column deeper than the
    /// reach finds no empty cell and the unrecorded swap fallback runs: the
    /// steam trades places with the water above it and no flow is recorded.
    func testPhasedReachCapsTheSteamColumnPush() throws {
        let columnDepth = 10
        let simulation = try advanceSteamUnderWaterColumn(schedule: .phased(workers: 2), columnDepth: columnDepth)
        let top = CellPosition(x: 0, y: columnDepth + 1)
        XCTAssertEqual(simulation.material(at: CellPosition(x: 0, y: 1)), .steam)
        XCTAssertEqual(simulation.material(at: top), .empty)
        XCTAssertTrue(simulation.chunkFlows.isEmpty)
        XCTAssertTrue(simulation.snapshot.chunkFlows.isEmpty)
        XCTAssertEqual(simulation.snapshot.liquidVelocity(at: top), .zero)
    }

    /// A column of three water cells (y = 1...3) over the steam (y = 0) lies
    /// within the phased reach: the water above the steam moves to the first
    /// empty cell, y = 4, a displacement of 3 cells. That push is the only
    /// recorded liquid move in chunk (0, 0) on the tick (the other water cells
    /// stay put), so the mean is (3 * 256) / 1 = 768, below the clamp.
    func testPhasedSteamColumnPushWithinReachIsRecorded() throws {
        let columnDepth = 3
        let simulation = try advanceSteamUnderWaterColumn(schedule: .phased(workers: 2), columnDepth: columnDepth)
        let landing = CellPosition(x: 0, y: columnDepth + 1)
        XCTAssertEqual(simulation.material(at: CellPosition(x: 0, y: 0)), .empty)
        XCTAssertEqual(simulation.material(at: CellPosition(x: 0, y: 1)), .steam)
        XCTAssertEqual(simulation.material(at: landing), .water)
        let flow = FlowVelocity(dx: 0, dy: 3 * 256)
        let chunk = ChunkPosition(x: 0, y: 0)
        XCTAssertEqual(simulation.chunkFlows, [chunk: flow])
        XCTAssertEqual(simulation.snapshot.chunkFlows, [ChunkFlowVelocity(position: chunk, velocity: flow)])
        XCTAssertEqual(simulation.snapshot.liquidVelocity(at: landing), flow)
    }

    // MARK: - Controlled chunk

    /// Ten water cells in ten columns of chunk (0, 0), dropped one tick apart
    /// from y = 63, so on one tick they are at ten different points of their
    /// acceleration (water falls 1, 2 or 3 cells per tick). The displacements
    /// are read from the cells' own positions before and after the tick, then
    /// the chunk's flow is compared with the arithmetic done by hand.
    func testTenFallingWaterCellsGiveTheHandComputedChunkFlow() throws {
        var simulation = Simulation(seed: 51)
        let columns = (0..<10).map { 2 + $0 * 4 }
        for (index, x) in columns.enumerated() {
            try simulation.enqueue(SimulationCommand(tick: UInt64(index + 1), position: CellPosition(x: x, y: 63),
                                                     material: .water))
        }
        // Water sealed in solid, one cell in a chunk without an entry and one
        // in the flowing chunk, and a sealed sand cell in the flowing chunk.
        let sealedElsewhere = CellPosition(x: 200, y: 10)
        let sealedInChunk = CellPosition(x: 50, y: 20)
        let sealedSand = CellPosition(x: 58, y: 20)
        try seal(sealedElsewhere, with: .water, in: &simulation)
        try seal(sealedInChunk, with: .water, in: &simulation)
        try seal(sealedSand, with: .sand, in: &simulation)

        let chunk = ChunkPosition(x: 0, y: 0)
        var before: [Int] = []
        for tick in 1...12 {
            try simulation.advance()
            guard tick >= 10 else { continue }
            let after = try columns.map { try XCTUnwrap(waterHeight(inColumn: $0, of: simulation), "tick \(tick)") }
            defer { before = after }
            guard tick >= 11 else { continue }
            let displacements = zip(before, after).map { $1 - $0 }
            let snapshot = simulation.snapshot
            if tick == 11 {
                // Six cells fall 3, three fall 2, one falls 1: sum -25 over 10
                // cells, -25 * 256 / 10 = -6400 / 10 = -640 exactly.
                XCTAssertEqual(displacements, [-3, -3, -3, -3, -3, -3, -2, -2, -2, -1])
                XCTAssertEqual(simulation.chunkFlows, [chunk: FlowVelocity(dx: 0, dy: -640)])
            } else {
                // Seven cells fall 3, three fall 2: sum -27 over 10 cells,
                // -27 * 256 / 10 = -6912 / 10 = -691.2, truncated toward zero
                // to -691 (rounding down would give -692).
                XCTAssertEqual(displacements, [-3, -3, -3, -3, -3, -3, -3, -2, -2, -2])
                XCTAssertEqual(simulation.chunkFlows, [chunk: FlowVelocity(dx: 0, dy: -691)])
                XCTAssertEqual(snapshot.chunkFlows, [ChunkFlowVelocity(position: chunk,
                                                                       velocity: FlowVelocity(dx: 0, dy: -691))])
                let flow = FlowVelocity(dx: 0, dy: -691)
                let fallingCell = CellPosition(x: columns[0], y: after[0])
                XCTAssertEqual(snapshot.liquidVelocity(at: fallingCell), flow, "cell in the moving column")
                XCTAssertEqual(snapshot.liquidVelocity(at: sealedElsewhere), .zero,
                               "still water in a chunk without an entry")
                XCTAssertNil(simulation.chunkFlows[SimulationGrid.locate(sealedElsewhere).0])
                // The field is one value per chunk: still water in the chunk
                // that flows reads that chunk's flow, a sand cell reads zero.
                XCTAssertEqual(snapshot.liquidVelocity(at: sealedInChunk), flow, "coarse: whole chunk")
                XCTAssertEqual(snapshot.liquidVelocity(at: sealedSand), .zero, "sand in the flowing chunk")
            }
        }
    }

    // MARK: - Lifecycle

    /// Four water cells fall down a one-cell-wide pit and settle on its floor.
    /// Whether the liquid moved on a tick is read from the cells' positions;
    /// the chunk has an entry on exactly those ticks, in the simulation and in
    /// its snapshot, and the water at rest reads zero velocity.
    func testChunkFlowEntryEndsOnTheTickAfterTheLastLiquidMove() throws {
        var simulation = Simulation(seed: 53)
        try simulation.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 10, y: -1), material: .solid))
        for y in 0..<20 {
            for x in [9, 11] {
                try simulation.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: y), material: .solid))
            }
        }
        for y in 10..<14 {
            try simulation.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 10, y: y), material: .water))
        }
        let chunk = ChunkPosition(x: 0, y: 0)
        try simulation.advance()
        XCTAssertTrue(simulation.chunkFlows.isEmpty, "placing water is not a move")
        var previous = waterHeights(inColumn: 10, of: simulation)
        XCTAssertEqual(previous, [10, 11, 12, 13])
        var hadEntry: [Bool] = []
        var moved: [Bool] = []
        for tick in 2...24 {
            try simulation.advance()
            let heights = waterHeights(inColumn: 10, of: simulation)
            XCTAssertEqual(heights.count, 4, "tick \(tick)")
            moved.append(heights != previous)
            hadEntry.append(simulation.chunkFlows[chunk] != nil)
            XCTAssertEqual(simulation.snapshot.chunkFlows.contains { $0.position == chunk }, hadEntry.last, "tick \(tick)")
            assertSnapshotMatchesChunkFlows(simulation)
            let top = CellPosition(x: 10, y: try XCTUnwrap(heights.last))
            if moved.last == true {
                let flow = try XCTUnwrap(simulation.chunkFlows[chunk], "tick \(tick)")
                XCTAssertEqual(flow.dx, 0, "tick \(tick)")
                XCTAssertLessThan(flow.dy, 0, "water falls, tick \(tick)")
                XCTAssertEqual(simulation.snapshot.liquidVelocity(at: top), flow, "tick \(tick)")
            } else {
                XCTAssertTrue(simulation.chunkFlows.isEmpty, "tick \(tick)")
                XCTAssertTrue(simulation.snapshot.chunkFlows.isEmpty, "tick \(tick)")
                XCTAssertEqual(simulation.snapshot.liquidVelocity(at: top), .zero, "tick \(tick)")
            }
            previous = heights
        }
        XCTAssertEqual(hadEntry, moved, "an entry exactly on the ticks the liquid moved")
        let lastMove = try XCTUnwrap(moved.lastIndex(of: true), "the water must fall")
        XCTAssertLessThan(lastMove + 1, moved.count, "the water must come to rest")
        XCTAssertTrue(hadEntry[lastMove], "entry on the last tick the liquid moved")
        XCTAssertFalse(hadEntry[lastMove + 1], "no entry on the next tick")
        XCTAssertEqual(previous, [0, 1, 2, 3], "the stack rests on the floor")
    }

    // MARK: - Recorder arithmetic

    /// The recorder-level and `FlowVelocity.mean` tests pin the clamp for both
    /// schedules. Ordinary moves stay far below it (water falls at most 3 cells
    /// per tick, any other liquid moves one cell). In a simulation tick the
    /// clamp is reachable only through the scan schedule's steam column push,
    /// which moves a liquid by the depth of its column in one move; under the
    /// phased schedule the reach limit caps a column push at 3 cells.
    func testRecorderTruncatesTheMeanAndClampsIt() {
        var recorder = ChunkFlowRecorder(worldRect: ChunkRegion(x: -1...1, y: -1...1))
        let chunk = ChunkPosition(x: 0, y: 0)
        recorder.add(dx: 0, dy: -9, at: chunk)
        XCTAssertEqual(recorder.finish(), [ChunkFlowVelocity(position: chunk, velocity: FlowVelocity(dx: 0, dy: -2048))])
        for dx in [-1, -1, -3] {
            recorder.add(dx: dx, dy: 0, at: chunk)
        }
        XCTAssertEqual(recorder.finish(), [ChunkFlowVelocity(position: chunk, velocity: FlowVelocity(dx: -426, dy: 0))])
        XCTAssertEqual(recorder.finish(), [], "finish clears the recorder")
    }

    func testRecorderSortsChunksInsideAndOutsideItsWorldRectByRowThenColumn() {
        var recorder = ChunkFlowRecorder(worldRect: ChunkRegion(x: 0...1, y: 0...1))
        recorder.add(dx: 1, dy: 0, at: ChunkPosition(x: 5, y: 5))
        recorder.add(dx: 0, dy: 1, at: ChunkPosition(x: 1, y: 0))
        recorder.add(dx: -1, dy: 0, at: ChunkPosition(x: -3, y: 0))
        recorder.add(dx: 0, dy: -1, at: ChunkPosition(x: 0, y: 1))
        recorder.add(from: CellPosition(x: 70, y: 3), to: CellPosition(x: 63, y: 2))
        XCTAssertEqual(recorder.finish(), [
            ChunkFlowVelocity(position: ChunkPosition(x: -3, y: 0), velocity: FlowVelocity(dx: -256, dy: 0)),
            ChunkFlowVelocity(position: ChunkPosition(x: 0, y: 0), velocity: FlowVelocity(dx: -1792, dy: -256)),
            ChunkFlowVelocity(position: ChunkPosition(x: 1, y: 0), velocity: FlowVelocity(dx: 0, dy: 256)),
            ChunkFlowVelocity(position: ChunkPosition(x: 0, y: 1), velocity: FlowVelocity(dx: 0, dy: -256)),
            ChunkFlowVelocity(position: ChunkPosition(x: 5, y: 5), velocity: FlowVelocity(dx: 256, dy: 0)),
        ])
    }

    // MARK: - liquidVelocity

    func testLiquidVelocityIsTheChunkFlowOnLiquidAndZeroElsewhere() throws {
        var simulation = Simulation(seed: 38)
        var start = CellPosition(x: 10, y: 20)
        try simulation.enqueue(SimulationCommand(tick: 1, position: start, material: .water))
        try simulation.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 40, y: 5), material: .solid))
        // A water cell sealed in solid never moves: chunk x 3 has no entry.
        let sealed = CellPosition(x: 200, y: 10)
        for dx in -1...1 {
            for dy in -1...1 where dx != 0 || dy != 0 {
                try simulation.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: sealed.x + dx, y: sealed.y + dy),
                                                         material: .solid))
            }
        }
        try simulation.enqueue(SimulationCommand(tick: 1, position: sealed, material: .water))
        var checkedMove = false
        for _ in 0..<6 where !checkedMove {
            try simulation.advance()
            guard let next = cells(of: .water, around: start, in: simulation).first else {
                return XCTFail("the free water cell must exist")
            }
            if next != start {
                let snapshot = simulation.snapshot
                let chunk = SimulationGrid.locate(next).0
                let flow = try XCTUnwrap(simulation.chunkFlows[chunk])
                XCTAssertNotEqual(flow, .zero)
                XCTAssertEqual(snapshot.liquidVelocity(at: next), flow)
                XCTAssertEqual(snapshot.liquidVelocity(at: CellPosition(x: 40, y: 5)), .zero, "solid cell")
                XCTAssertEqual(snapshot.liquidVelocity(at: CellPosition(x: 30, y: 30)), .zero, "empty cell")
                XCTAssertEqual(snapshot.liquidVelocity(at: sealed), .zero, "liquid in a chunk without an entry")
                XCTAssertNil(simulation.chunkFlows[SimulationGrid.locate(sealed).0])
                XCTAssertEqual(snapshot.liquidVelocity(at: CellPosition(x: 2_000_000, y: 0)), .zero, "out of bounds")
                XCTAssertEqual(snapshot.liquidVelocity(at: CellPosition(x: 0, y: -2_000_000)), .zero, "out of bounds")
                checkedMove = true
            }
            start = next
        }
        XCTAssertTrue(checkedMove, "the free water cell must fall")
    }

    // MARK: - Publication

    func testRemovingAResidentChunkDropsOnlyItsFlow() throws {
        var simulation = try Simulation(seed: 39, streamingWorldRect: ChunkRegion(x: 0...3, y: -4 ... -1), workers: 1)
        let flowing = [ChunkPosition(x: 0, y: -1), ChunkPosition(x: 1, y: -1)]
        for position in flowing {
            var cells = [Material](repeating: .empty, count: SimulationGrid.cellCount)
            for localX in 20..<44 {
                cells[40 * SimulationGrid.chunkSize + localX] = .water
            }
            try simulation.installResidentChunk(ChunkSnapshot(position: position, cells: cells), externallyModified: false)
        }
        for _ in 0..<6 where Set(simulation.chunkFlows.keys) != Set(flowing) {
            try simulation.advance(activeChunks: ChunkRegion(x: 0...1, y: -1 ... -1))
        }
        XCTAssertEqual(Set(simulation.chunkFlows.keys), Set(flowing), "both chunks must flow in one tick")
        let kept = try XCTUnwrap(simulation.chunkFlows[flowing[1]])

        _ = try simulation.removeResidentChunk(at: flowing[0])
        XCTAssertEqual(simulation.chunkFlows, [flowing[1]: kept])
        XCTAssertEqual(simulation.snapshot.chunkFlows, [ChunkFlowVelocity(position: flowing[1], velocity: kept)])
    }

    func testThrowingAdvanceLeavesTheFlowFieldAndDigestUnchanged() throws {
        let restored: [ChunkPosition: FlowVelocity] = [
            ChunkPosition(x: 0, y: 0): FlowVelocity(dx: 256, dy: -512),
            ChunkPosition(x: -2, y: 1): FlowVelocity(dx: -3, dy: 0),
        ]
        var simulation = Simulation(seed: 40, tick: UInt64.max, randomState: 40,
                                    worldRect: ChunkRegion(x: -8...7, y: -8...7), chunksWithMotion: [:],
                                    commands: [:], chunkFlows: restored)
        let before = simulation.snapshot
        XCTAssertEqual(simulation.chunkFlows, restored)
        XCTAssertEqual(before.chunkFlows, [
            ChunkFlowVelocity(position: ChunkPosition(x: 0, y: 0), velocity: FlowVelocity(dx: 256, dy: -512)),
            ChunkFlowVelocity(position: ChunkPosition(x: -2, y: 1), velocity: FlowVelocity(dx: -3, dy: 0)),
        ])
        XCTAssertThrowsError(try simulation.advance())
        XCTAssertEqual(simulation.chunkFlows, restored)
        XCTAssertEqual(simulation.snapshot.chunkFlows, before.chunkFlows)
        XCTAssertEqual(simulation.snapshot.digest, before.digest)
    }

    func testCompletedAdvanceWithoutLiquidMovesClearsTheFlowField() throws {
        var simulation = Simulation(seed: 41, tick: 5, randomState: 41,
                                    worldRect: ChunkRegion(x: -8...7, y: -8...7), chunksWithMotion: [:],
                                    commands: [:], chunkFlows: [ChunkPosition(x: 1, y: 1): FlowVelocity(dx: 0, dy: -256)])
        XCTAssertFalse(simulation.snapshot.chunkFlows.isEmpty)
        try simulation.advance()
        XCTAssertTrue(simulation.chunkFlows.isEmpty)
        XCTAssertTrue(simulation.snapshot.chunkFlows.isEmpty)
    }

    /// Water poured into oil under the scan schedule publishes the same flow
    /// field on every tick of two runs.
    func testScanFlowFieldIsReproducible() throws {
        func run() throws -> [[ChunkPosition: FlowVelocity]] {
            var simulation = Simulation(seed: 42)
            for x in -32..<32 {
                try simulation.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: -1), material: .solid))
                for y in 0..<4 {
                    try simulation.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: y), material: .oil))
                }
            }
            for y in 30..<34 {
                for x in -8..<8 {
                    try simulation.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: y), material: .water))
                }
            }
            var flows: [[ChunkPosition: FlowVelocity]] = []
            for _ in 0..<40 {
                try simulation.advance()
                assertSnapshotMatchesChunkFlows(simulation)
                flows.append(simulation.chunkFlows)
            }
            return flows
        }
        let first = try run()
        XCTAssertFalse(first.allSatisfy(\.isEmpty), "liquid must move")
        XCTAssertEqual(first, try run())
    }

    // MARK: - Helpers

    /// Advances `ticks` times following the single cell of `material` that
    /// starts at `start`. After each tick the flow field must be exactly that
    /// cell's move, credited to its destination chunk, when `recorded`, and
    /// empty otherwise. Returns the moves.
    private func followSingleCell(_ material: Material, from start: CellPosition, in simulation: inout Simulation,
                                  ticks: Int, recorded: Bool, file: StaticString = #filePath,
                                  line: UInt = #line) throws -> [(from: CellPosition, to: CellPosition)] {
        var position = start
        var moves: [(from: CellPosition, to: CellPosition)] = []
        for tick in 1...ticks {
            try simulation.advance()
            let found = cells(of: material, around: position, in: simulation)
            guard found.count == 1, let next = found.first else {
                XCTFail("\(material): expected one cell near \(position) at tick \(tick), found \(found)",
                        file: file, line: line)
                return moves
            }
            var expected: [ChunkPosition: FlowVelocity] = [:]
            if next != position {
                moves.append((position, next))
                if recorded {
                    expected[SimulationGrid.locate(next).0] = FlowVelocity.mean(
                        sumDX: next.x - position.x, sumDY: next.y - position.y, count: 1)
                }
            }
            XCTAssertEqual(simulation.chunkFlows, expected, "\(material) at tick \(tick)", file: file, line: line)
            assertSnapshotMatchesChunkFlows(simulation, file: file, line: line)
            position = next
        }
        return moves
    }

    /// Queues `material` at `position` on tick 1, enclosed by solid on all
    /// eight sides so it never moves.
    private func seal(_ position: CellPosition, with material: Material, in simulation: inout Simulation) throws {
        for dx in -1...1 {
            for dy in -1...1 where dx != 0 || dy != 0 {
                try simulation.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: position.x + dx, y: position.y + dy),
                                                         material: .solid))
            }
        }
        try simulation.enqueue(SimulationCommand(tick: 1, position: position, material: material))
    }

    /// The y of the one water cell in chunk row 0 of column `x` (nil if none or several).
    private func waterHeight(inColumn x: Int, of simulation: Simulation) -> Int? {
        let found = waterHeights(inColumn: x, of: simulation)
        return found.count == 1 ? found[0] : nil
    }

    /// The y of every water cell in chunk row 0 of column `x`, ascending.
    private func waterHeights(inColumn x: Int, of simulation: Simulation) -> [Int] {
        (0..<SimulationGrid.chunkSize).filter { simulation.material(at: CellPosition(x: x, y: $0)) == .water }
    }

    /// Positions within 16 cells of `center` holding `material`.
    private func cells(of material: Material, around center: CellPosition, in simulation: Simulation) -> [CellPosition] {
        var found: [CellPosition] = []
        for y in (center.y - 16)...(center.y + 16) {
            for x in (center.x - 16)...(center.x + 16) where simulation.material(at: CellPosition(x: x, y: y)) == material {
                found.append(CellPosition(x: x, y: y))
            }
        }
        return found
    }

    /// The snapshot carries the simulation's flow field, sorted by (y, x).
    private func assertSnapshotMatchesChunkFlows(_ simulation: Simulation, file: StaticString = #filePath,
                                                 line: UInt = #line) {
        let published = simulation.snapshot.chunkFlows
        let expected = simulation.chunkFlows.map { ChunkFlowVelocity(position: $0.key, velocity: $0.value) }
            .sorted { ($0.position.y, $0.position.x) < ($1.position.y, $1.position.x) }
        XCTAssertEqual(published, expected, file: file, line: line)
    }
}
