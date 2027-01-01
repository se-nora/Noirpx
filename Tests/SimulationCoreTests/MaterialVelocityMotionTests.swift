import WorldTestSupport
import XCTest
@testable import SimulationCore

final class MaterialVelocityMotionTests: XCTestCase {
    func testSandAcceleratesAndCarriesSubCellTravel() throws {
        var simulation = Simulation(seed: 27)
        let start = CellPosition(x: 0, y: 10)
        try simulation.enqueue(SimulationCommand(tick: 1, position: start, material: .sand))

        try simulation.advance()
        XCTAssertEqual(try simulation.snapshot.material(at: start), .sand)
        XCTAssertEqual(try simulation.snapshot.motionState(at: start),
                       MaterialMotionState(velocityYQ8: -128, travelRemainderQ8: -128))

        try simulation.advance()
        let afterOneCell = CellPosition(x: 0, y: 9)
        XCTAssertEqual(try simulation.snapshot.material(at: afterOneCell), .sand)
        XCTAssertEqual(try simulation.snapshot.motionState(at: afterOneCell),
                       MaterialMotionState(velocityYQ8: -256, travelRemainderQ8: -128))

        try simulation.advance()
        let afterTwoMore = CellPosition(x: 0, y: 7)
        XCTAssertEqual(try simulation.snapshot.material(at: afterTwoMore), .sand)
        XCTAssertEqual(try simulation.snapshot.motionState(at: afterTwoMore),
                       MaterialMotionState(velocityYQ8: -384, travelRemainderQ8: 0))
    }

    func testWaterVelocityCapsAndLandingClearsMotion() throws {
        var simulation = Simulation(seed: 2)
        try simulation.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: 50), material: .water))
        for _ in 0..<18 { try simulation.advance() }
        let water = try XCTUnwrap(simulation.snapshot.fullChunks
            .flatMap { chunk in chunk.cells.enumerated().compactMap { $0.element == .water ? (chunk, $0.offset) : nil } }
            .first)
        XCTAssertEqual(water.0.velocityYQ8[water.1], -768)

        var blocked = Simulation(seed: 3)
        try blocked.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: 1), material: .sand))
        try blocked.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: 0), material: .solid))
        try blocked.advance()
        let sandPosition = try XCTUnwrap((-1...1).flatMap { x in [0, 1].map { y in CellPosition(x: x, y: y) } }
            .first {
            try blocked.snapshot.material(at: $0) == .sand
        })
        XCTAssertEqual(try blocked.snapshot.motionState(at: sandPosition), .zero)
    }

    func testSandTerminalVelocityIsReachedAndNeverExceeded() throws {
        var simulation = Simulation(seed: 4)
        try simulation.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: 60), material: .sand))
        var observed: [Int32] = []
        for _ in 0..<8 {
            try simulation.advance()
            let velocities = simulation.snapshot.fullChunks.flatMap { chunk in
                chunk.cells.indices.compactMap { chunk.cells[$0] == .sand ? chunk.velocityYQ8[$0] : nil }
            }
            observed.append(try XCTUnwrap(velocities.first))
        }
        XCTAssertEqual(observed, [-128, -256, -384, -512, -512, -512, -512, -512])
    }

    func testExplicitReplacementAndDensityDisplacementResetAndTransferMotion() throws {
        var simulation = Simulation(seed: 9)
        let sand = CellPosition(x: 0, y: 1)
        let water = CellPosition(x: 0, y: 0)
        try simulation.enqueue(SimulationCommand(tick: 1, position: sand, material: .sand))
        try simulation.enqueue(SimulationCommand(tick: 1, position: water, material: .water))
        try simulation.advance()
        simulation.setMotionState(MaterialMotionState(velocityYQ8: -256, travelRemainderQ8: -64), at: sand)
        simulation.setMotionState(MaterialMotionState(velocityYQ8: -128, travelRemainderQ8: -32), at: water)
        simulation.set(.sand, at: sand)
        XCTAssertEqual(try simulation.snapshot.motionState(at: sand), .zero)
        simulation.setMotionState(MaterialMotionState(velocityYQ8: -128, travelRemainderQ8: -32), at: water)

        try simulation.advance()
        let movedWater = try XCTUnwrap(simulation.snapshot.fullChunks
            .flatMap { chunk in chunk.cells.enumerated().compactMap { $0.element == .water ? (chunk, $0.offset) : nil } }
            .first)
        XCTAssertNotEqual(movedWater.0.velocityYQ8[movedWater.1], 0)
    }

    func testHeldPaintStreamsInsteadOfHangingAtTheSource() throws {
        var simulation = Simulation(seed: 31)
        let source = CellPosition(x: 0, y: 200)
        for tick in 1...20 {
            try simulation.enqueue(.init(tick: UInt64(tick), position: source, material: .water))
        }
        for _ in 0..<20 { try simulation.advance() }
        let count = simulation.snapshot.fullChunks.reduce(0) { $0 + $1.cells.filter { $0 == .water }.count }
        XCTAssertGreaterThanOrEqual(count, 10)
    }

    func testFallingWaterIsMarkedMovedAndNotDisplacedAgainInTheSameTick() throws {
        var simulation = Simulation(seed: 12)
        let water = CellPosition(x: 0, y: 2)
        simulation.set(.solid, at: .init(x: 0, y: 0))
        simulation.set(.water, at: water)
        simulation.set(.sand, at: .init(x: 1, y: 2))
        simulation.set(.solid, at: .init(x: 1, y: 1))
        simulation.setMotionState(.init(velocityYQ8: -128, travelRemainderQ8: 0), at: water)
        try simulation.advance()
        XCTAssertEqual(try simulation.snapshot.material(at: .init(x: 0, y: 1)), .water)
    }

    func testReactionOnDisplacedWaterNeverYieldsUnsavableMotion() throws {
        let carrier = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        var simulation = Simulation(seed: DailyWorld.seed)
        for x in -64..<64 { simulation.set(.solid, at: .init(x: x, y: -1)) }
        for x in 0...8 {
            for (y, material) in [(30, Material.water), (31, .lava), (32, .sand)] {
                try simulation.enqueue(SimulationCommand(tick: 1, position: .init(x: x, y: y), material: material))
            }
        }
        for tick in 1...60 {
            try simulation.advance()
            let restored = try reloadedThroughRunSave(simulation, carriedBy: carrier)
            XCTAssertEqual(restored.snapshot.digest, simulation.snapshot.digest, "tick \(tick)")
        }
    }

    func testMotionLookupBoundsAndSnapshotDigestSensitivity() throws {
        var cells = [Material](repeating: .empty, count: SimulationGrid.cellCount)
        var velocity = [Int32](repeating: 0, count: SimulationGrid.cellCount)
        let remainders = [Int32](repeating: 0, count: SimulationGrid.cellCount)
        let index = SimulationGrid.locate(.init(x: 1, y: 1)).1
        cells[index] = .sand
        velocity[index] = -128
        let chunk = ChunkSnapshot(position: .init(x: 0, y: 0), cells: cells,
                                  velocityYQ8: velocity, travelRemainderQ8: remainders)
        let first = SimulationSnapshot(tick: 0, seed: 1, randomState: 1, chunks: [chunk],
                                       blastFlash: .init(cells: [], tick: 0), projectiles: [], debris: [], rigidBodies: [])
        velocity[index] = -256
        let otherChunk = ChunkSnapshot(position: .init(x: 0, y: 0), cells: cells,
                                       velocityYQ8: velocity, travelRemainderQ8: remainders)
        let second = SimulationSnapshot(tick: 0, seed: 1, randomState: 1, chunks: [otherChunk],
                                        blastFlash: .init(cells: [], tick: 0), projectiles: [], debris: [], rigidBodies: [])
        XCTAssertNotEqual(first, second)
        XCTAssertNotEqual(first.digest, second.digest)
        XCTAssertEqual(try first.motionState(at: .init(x: 1, y: 1)).velocityYQ8, -128)
        XCTAssertEqual(try first.motionState(at: .init(x: 63, y: 63)), .zero)
        XCTAssertThrowsError(try first.motionState(at: .init(x: Simulation.coordinateBounds.upperBound + 1, y: 0)))
    }

    func testDigestV21GoldenCanonicalByteOrder() {
        var leftCells = [Material](repeating: .empty, count: SimulationGrid.cellCount)
        var leftThermals = [ThermalCellState](repeating: .zero, count: SimulationGrid.cellCount)
        var leftVelocity = [Int32](repeating: 0, count: SimulationGrid.cellCount)
        var leftRemainder = [Int32](repeating: 0, count: SimulationGrid.cellCount)
        leftCells[4095] = .sand
        leftThermals[4095] = ThermalCellState(
            temperature: 0x1234, latentHeat: 0x5bcd, isBurning: true, burnElapsed: 0x5678, fireElapsed: 0x9abc
        )
        leftVelocity[4095] = -128
        leftRemainder[4095] = -64
        let left = ChunkSnapshot(position: .init(x: -1, y: 0), cells: leftCells,
                                 thermalStates: leftThermals, velocityYQ8: leftVelocity,
                                 travelRemainderQ8: leftRemainder)

        var rightCells = [Material](repeating: .empty, count: SimulationGrid.cellCount)
        var rightThermals = [ThermalCellState](repeating: .zero, count: SimulationGrid.cellCount)
        var rightVelocity = [Int32](repeating: 0, count: SimulationGrid.cellCount)
        var rightRemainder = [Int32](repeating: 0, count: SimulationGrid.cellCount)
        rightCells[0] = .water
        rightThermals[0] = ThermalCellState(
            temperature: 0x4321, latentHeat: -0x5bcd, isBurning: false, burnElapsed: 0x1111, fireElapsed: 0x2222
        )
        rightVelocity[0] = -256
        rightRemainder[0] = -128
        let right = ChunkSnapshot(position: .init(x: 0, y: 0), cells: rightCells,
                                  thermalStates: rightThermals, velocityYQ8: rightVelocity,
                                  travelRemainderQ8: rightRemainder)

        let snapshot = SimulationSnapshot(
            tick: 9, seed: 0x0102030405060708, randomState: 0x1112131415161718,
            chunks: [right, left], blastFlash: .init(cells: [], tick: 0),
            projectiles: [], debris: [], rigidBodies: []
        )
        XCTAssertEqual(SimulationSnapshot.digestVersion, 24)
        // The canonical bytes end with the flow block: a count word of zero here.
        // Re-pinned for digest version 24: the version word and a thermal record of
        // 10 bytes per cell (was 0xd74282c47b3c866f).
        XCTAssertEqual(snapshot.digest, 0xabdcadaee466ca13)

        // Two flows: count word 2, then per entry the x and y words and dx, dy as
        // two little-endian bytes each (negative components as two's complement).
        let flowing = SimulationSnapshot(
            tick: 9, seed: 0x0102030405060708, randomState: 0x1112131415161718,
            chunks: [right, left], blastFlash: .init(cells: [], tick: 0),
            projectiles: [], debris: [], rigidBodies: [],
            chunkFlows: [
                ChunkFlowVelocity(position: .init(x: 2, y: -1), velocity: FlowVelocity(dx: -2048, dy: 7)),
                ChunkFlowVelocity(position: .init(x: -3, y: 2), velocity: FlowVelocity(dx: 300, dy: -1))
            ]
        )
        // Re-pinned for digest version 24 (was 0xda8d638153517f15).
        XCTAssertEqual(flowing.digest, 0x81d153514e136229)
    }

    func testSameSeedReplayComparesMotionStateEachTick() throws {
        func makeSimulation() throws -> Simulation {
            var simulation = Simulation(seed: 0x5151)
            try simulation.enqueue(.init(tick: 1, position: .init(x: -2, y: 20), material: .sand))
            try simulation.enqueue(.init(tick: 1, position: .init(x: 0, y: 24), material: .water))
            try simulation.enqueue(.init(tick: 1, position: .init(x: 2, y: 30), material: .steam))
            return simulation
        }

        var first = try makeSimulation()
        var second = try makeSimulation()
        var observedMotion = false
        for _ in 0..<32 {
            try first.advance()
            try second.advance()
            let firstSnapshot = first.snapshot
            let secondSnapshot = second.snapshot
            XCTAssertEqual(firstSnapshot, secondSnapshot)
            for (firstChunk, secondChunk) in zip(firstSnapshot.fullChunks, secondSnapshot.fullChunks) {
                XCTAssertEqual(firstChunk.velocityYQ8, secondChunk.velocityYQ8)
                XCTAssertEqual(firstChunk.travelRemainderQ8, secondChunk.travelRemainderQ8)
                observedMotion = observedMotion || firstChunk.velocityYQ8.contains(where: { $0 != 0 })
                    || firstChunk.travelRemainderQ8.contains(where: { $0 != 0 })
            }
        }
        XCTAssertTrue(observedMotion)
    }

    func testHighSpeedSweepStopsAfterOneClearCell() throws {
        var simulation = Simulation(seed: 91)
        let sand = CellPosition(x: 0, y: 3)
        try simulation.enqueue(.init(tick: 1, position: sand, material: .sand))
        try simulation.enqueue(.init(tick: 1, position: .init(x: 0, y: 1), material: .solid))
        try simulation.advance()
        simulation.setMotionState(.init(velocityYQ8: -512), at: sand)

        try simulation.advance()

        XCTAssertEqual(try simulation.snapshot.material(at: .init(x: 0, y: 2)), .sand)
        XCTAssertEqual(try simulation.snapshot.material(at: .init(x: 0, y: 1)), .solid)
        XCTAssertEqual(try simulation.snapshot.motionState(at: .init(x: 0, y: 2)), .zero)
    }

    func testMotionOnlyWritesPreserveRetainedSnapshotAndDirtyChunk() throws {
        var simulation = Simulation(seed: 77)
        let position = CellPosition(x: 4, y: 20)
        try simulation.enqueue(SimulationCommand(tick: 1, position: position, material: .sand))
        try simulation.advance()
        let retained = simulation.snapshot
        let retainedMotion = try retained.motionState(at: position)
        _ = simulation.takeDirtyChunks()

        simulation.setMotionState(MaterialMotionState(velocityYQ8: -128, travelRemainderQ8: -64), at: position)
        let updated = simulation.snapshot
        XCTAssertEqual(try retained.motionState(at: position), retainedMotion)
        XCTAssertEqual(try updated.motionState(at: position),
                       MaterialMotionState(velocityYQ8: -128, travelRemainderQ8: -64))
        XCTAssertFalse(updated.chunks.dirty.isEmpty)
    }

    func testActiveBoundaryStopsVerticalSweepAndRisingSteamKeepsItsDragPhase() throws {
        var frozenBoundary = Simulation(seed: 8)
        let edgeSand = CellPosition(x: 0, y: 65)
        try frozenBoundary.enqueue(SimulationCommand(tick: 1, position: edgeSand, material: .sand))
        try frozenBoundary.advance(activeChunks: ChunkRegion(x: 0...0, y: 1...1))
        frozenBoundary.setMotionState(.init(velocityYQ8: -512), at: edgeSand)
        try frozenBoundary.advance(activeChunks: ChunkRegion(x: 0...0, y: 1...1))
        XCTAssertEqual(try frozenBoundary.snapshot.material(at: .init(x: 0, y: 65)), .empty)
        XCTAssertEqual(try frozenBoundary.snapshot.material(at: .init(x: 0, y: 64)), .sand)
        XCTAssertEqual(try frozenBoundary.snapshot.material(at: .init(x: 0, y: 63)), .empty)
        XCTAssertEqual(try frozenBoundary.snapshot.motionState(at: .init(x: 0, y: 64)), .zero)

        var steam = Simulation(seed: 8)
        let steamStart = CellPosition(x: 5, y: 10)
        steam.set(.steam, at: steamStart, thermal: ThermalCellState(temperature: 1_600, steamDragPhase: 7))
        try steam.advance()
        try steam.advance()
        let risen = CellPosition(x: 5, y: 11)
        XCTAssertEqual(try steam.snapshot.material(at: risen), .steam)
        XCTAssertEqual(try steam.snapshot.thermalState(at: risen).steamDragPhase, 7)

        var condensing = Simulation(seed: 8)
        let condenseAt = CellPosition(x: 8, y: 8)
        condensing.set(.steam, at: condenseAt,
                       thermal: ThermalCellState(temperature: 1_280, latentHeat: -449, steamDragPhase: 3))
        // Every tile takes its heat turn within four ticks.
        for _ in 0..<4 { try condensing.advance() }
        let column = (0...16).map { CellPosition(x: condenseAt.x, y: $0) }
        XCTAssertTrue(column.allSatisfy { condensing.material(at: $0) != .steam })
        let water = try XCTUnwrap(column.first { condensing.material(at: $0) == .water })
        let state = try condensing.thermalState(at: water)
        XCTAssertEqual(state.steamDragPhase, 0)
        XCTAssertEqual(state.temperatureCelsius, 100, accuracy: 1)
    }
}
