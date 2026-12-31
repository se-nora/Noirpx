import WorldTestSupport
import XCTest
@testable import SimulationCore

/// Every `StreamedWorldError` case is thrown where documented, and every throw
/// leaves the world or simulation exactly as it was.
final class StreamedWorldErrorTests: XCTestCase {
    private let seed: UInt64 = DailyWorld.seed
    /// A focus in band 0, away from the world edges.
    private let focus = CellPosition(x: 4_000, y: -3_000)

    private struct WorldFingerprint: Equatable {
        let snapshot: SimulationSnapshot
        let stats: StreamedWorld.Stats
        let store: ModifiedChunkStore
        let focus: CellPosition?
        let tick: UInt64
        let resident: Set<ChunkPosition>
        let randomState: UInt64

        init(_ world: StreamedWorld) {
            snapshot = world.snapshot
            stats = world.stats
            store = world.store
            focus = world.focus
            tick = world.currentTick
            resident = world.residentChunks
            randomState = world.simulation.currentRandomState
        }
    }

    private struct SimulationFingerprint: Equatable {
        let snapshot: SimulationSnapshot
        let tick: UInt64
        let randomState: UInt64
        let resident: Set<ChunkPosition>
        let allocated: Int

        init(_ simulation: Simulation) {
            snapshot = simulation.snapshot
            tick = simulation.currentTick
            randomState = simulation.currentRandomState
            resident = simulation.residentChunks
            allocated = simulation.allocatedChunkCount
        }
    }

    private func assertWorldThrows(_ expected: StreamedWorldError, _ world: inout StreamedWorld,
                                   file: StaticString = #filePath, line: UInt = #line,
                                   _ call: (inout StreamedWorld) throws -> Void) {
        let before = WorldFingerprint(world)
        XCTAssertThrowsError(try call(&world), file: file, line: line) { error in
            XCTAssertEqual(error as? StreamedWorldError, expected, file: file, line: line)
        }
        XCTAssertEqual(WorldFingerprint(world), before, "state changed after \(expected)", file: file, line: line)
    }

    private func assertSimulationThrows(_ expected: StreamedWorldError, _ simulation: inout Simulation,
                                        file: StaticString = #filePath, line: UInt = #line,
                                        _ call: (inout Simulation) throws -> Void) {
        let before = SimulationFingerprint(simulation)
        XCTAssertThrowsError(try call(&simulation), file: file, line: line) { error in
            XCTAssertEqual(error as? StreamedWorldError, expected, file: file, line: line)
        }
        XCTAssertEqual(SimulationFingerprint(simulation), before, "state changed after \(expected)",
                       file: file, line: line)
    }

    private func startedWorld() throws -> StreamedWorld {
        var world = try StreamedWorld(seed: seed)
        _ = try world.recenter(on: focus)
        _ = try world.advance(focus: focus)
        return world
    }

    private func gatedSimulation() throws -> Simulation {
        try Simulation(seed: seed, streamingWorldRect: StreamedWorld.worldChunks, workers: 1)
    }

    private func emptyContent(_ position: ChunkPosition) -> ChunkSnapshot {
        ChunkSnapshot(position: position, cells: [Material](repeating: .empty, count: 4_096))
    }

    /// A non-empty chunk with one empty cell carrying `thermal` or motion.
    private func malformed(thermal: ThermalCellState = .zero, velocity: Int32 = 0,
                           remainder: Int32 = 0) -> ChunkSnapshot {
        var cells = [Material](repeating: .solid, count: 4_096)
        cells[100] = .empty
        var thermalStates = [ThermalCellState](repeating: .zero, count: 4_096)
        var velocities = [Int32](repeating: 0, count: 4_096)
        var remainders = [Int32](repeating: 0, count: 4_096)
        thermalStates[100] = thermal
        velocities[100] = velocity
        remainders[100] = remainder
        return ChunkSnapshot(position: ChunkPosition(x: 10, y: -10), cells: cells, thermalStates: thermalStates,
                             velocityYQ8: velocities, travelRemainderQ8: remainders)
    }

    // MARK: - Gated Simulation

    func testInstallOnUngatedSimulationThrowsNotResidencyGated() {
        var simulation = Simulation(seed: seed)
        assertSimulationThrows(.notResidencyGated, &simulation) {
            try $0.installResidentChunk(self.emptyContent(ChunkPosition(x: 0, y: 0)), externallyModified: false)
        }
    }

    func testRemoveOnUngatedSimulationThrowsNotResidencyGated() {
        var simulation = Simulation(seed: seed)
        simulation.set(.solid, at: CellPosition(x: 1, y: 1))
        assertSimulationThrows(.notResidencyGated, &simulation) {
            _ = try $0.removeResidentChunk(at: ChunkPosition(x: 0, y: 0))
        }
    }

    func testEncodedCaveRunThrowsUnsupportedForStreamedWorld() throws {
        let world = try startedWorld()
        XCTAssertThrowsError(try world.simulation.encodedCaveRun(
            digest: 0, characterPosition: CellPosition(x: 0, y: 0), characterGrounded: true,
            characterVerticalVelocity: 0, characterVerticalRemainder: 0)) { error in
            XCTAssertEqual(error as? StreamedWorldError, .unsupportedForStreamedWorld)
        }
    }

    func testLoadCaveRunThrowsUnsupportedForStreamedWorld() throws {
        var reference = Simulation(seed: seed)
        reference.set(.solid, at: CellPosition(x: 3, y: 3))
        let bytes = try reference.encodedCaveRun(digest: reference.snapshot.digest,
                                                 characterPosition: CellPosition(x: 0, y: 8), characterGrounded: true,
                                                 characterVerticalVelocity: 0, characterVerticalRemainder: 0)
        var simulation = try startedWorld().simulation
        assertSimulationThrows(.unsupportedForStreamedWorld, &simulation) { try $0.loadCaveRun(from: bytes) }
    }

    func testLoadRunSaveStateThrowsUnsupportedForStreamedWorld() throws {
        let codec = SaveCodec()
        let state = try codec.decodeRun(try codec.encodeRun(try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)))
        var simulation = try startedWorld().simulation
        assertSimulationThrows(.unsupportedForStreamedWorld, &simulation) { try $0.loadRunSaveState(state) }
    }

    func testInstallOutsideWorldThrowsChunkOutsideWorld() throws {
        var simulation = try gatedSimulation()
        for position in [ChunkPosition(x: 256, y: -1), ChunkPosition(x: 0, y: 0), ChunkPosition(x: -1, y: -513)] {
            assertSimulationThrows(.chunkOutsideWorld(position), &simulation) {
                try $0.installResidentChunk(self.emptyContent(position), externallyModified: false)
            }
        }
    }

    func testRemoveOutsideWorldThrowsChunkOutsideWorld() throws {
        var simulation = try gatedSimulation()
        for position in [ChunkPosition(x: 256, y: -1), ChunkPosition(x: 0, y: 0), ChunkPosition(x: -1, y: -513)] {
            assertSimulationThrows(.chunkOutsideWorld(position), &simulation) {
                _ = try $0.removeResidentChunk(at: position)
            }
        }
    }

    func testSecondInstallThrowsChunkAlreadyResident() throws {
        var simulation = try gatedSimulation()
        let position = ChunkPosition(x: 4, y: -4)
        let content = StreamedWorldGenerator(seed: seed).simulationChunkContent(at: position)
        try simulation.installResidentChunk(content, externallyModified: false)
        assertSimulationThrows(.chunkAlreadyResident(position), &simulation) {
            try $0.installResidentChunk(content, externallyModified: true)
        }
        XCTAssertFalse(simulation.isExternallyModified(position))
    }

    func testRemoveNonResidentThrowsChunkNotResident() throws {
        var simulation = try gatedSimulation()
        assertSimulationThrows(.chunkNotResident(ChunkPosition(x: 4, y: -4)), &simulation) {
            _ = try $0.removeResidentChunk(at: ChunkPosition(x: 4, y: -4))
        }
    }

    func testMalformedContent_WrongCellCount() throws {
        var simulation = try gatedSimulation()
        let content = ChunkSnapshot(position: ChunkPosition(x: 10, y: -10),
                                    cells: [Material](repeating: .solid, count: 4_095))
        assertSimulationThrows(.malformedChunkContent(content.position), &simulation) {
            try $0.installResidentChunk(content, externallyModified: false)
        }
    }

    func testMalformedContent_EmptyCellWithThermal() throws {
        var simulation = try gatedSimulation()
        let content = malformed(thermal: ThermalCellState(temperature: 1))
        assertSimulationThrows(.malformedChunkContent(content.position), &simulation) {
            try $0.installResidentChunk(content, externallyModified: false)
        }
        XCTAssertFalse(simulation.isResident(content.position))
    }

    func testMalformedContent_EmptyCellWithVelocity() throws {
        var simulation = try gatedSimulation()
        let content = malformed(velocity: -256)
        assertSimulationThrows(.malformedChunkContent(content.position), &simulation) {
            try $0.installResidentChunk(content, externallyModified: false)
        }
    }

    func testMalformedContent_EmptyCellWithTravelRemainder() throws {
        var simulation = try gatedSimulation()
        let content = malformed(remainder: 3)
        assertSimulationThrows(.malformedChunkContent(content.position), &simulation) {
            try $0.installResidentChunk(content, externallyModified: false)
        }
    }

    func testGatedAdvanceWithoutRegionThrowsActiveRegionRequired() throws {
        var simulation = try startedWorld().simulation
        assertSimulationThrows(.activeRegionRequired, &simulation) { try $0.advance() }
    }

    func testGatedAdvanceWithNonResidentRegionThrowsActiveRegionNotResident() throws {
        let world = try startedWorld()
        var simulation = world.simulation
        let focusChunk = ChunkPosition(cell: focus)
        let command = SimulationCommand(tick: simulation.currentTick + 1,
                                        position: CellPosition(x: focus.x, y: focus.y), material: .solid)
        try simulation.enqueue(command)
        let region = ChunkRegion(x: focusChunk.x...(focusChunk.x + 9), y: focusChunk.y...focusChunk.y)
        assertSimulationThrows(.activeRegionNotResident(ChunkPosition(x: focusChunk.x + 7, y: focusChunk.y)),
                               &simulation) { try $0.advance(activeChunks: region) }
        try simulation.advance(activeChunks: StreamedWorld.chunkWindow(around: focus, radius: 4))
        XCTAssertEqual(simulation.material(at: command.position), .solid, "the queued command still applies")
    }

    // MARK: - World driver

    func testInstallBudgetZeroAndFiveThrowInvalidInstallBudget() {
        for budget in [0, 5] {
            XCTAssertThrowsError(try StreamedWorld(seed: seed, installBudgetPerTick: budget)) { error in
                XCTAssertEqual(error as? StreamedWorldError, .invalidInstallBudget(budget))
            }
        }
    }

    func testAdvanceOnFreshWorldThrowsNotStarted() throws {
        var world = try StreamedWorld(seed: seed)
        assertWorldThrows(.notStarted, &world) { _ = try $0.advance(focus: self.focus) }
        XCTAssertEqual(world.stats.allocatedSimulationChunks, 0)
    }

    func testRecenterWithQueuedCommandThrowsCommandsPending() throws {
        var world = try startedWorld()
        try world.enqueue(SimulationCommand(tick: world.currentTick + 1, position: focus, material: .sand))
        assertWorldThrows(.commandsPending, &world) { _ = try $0.recenter(on: CellPosition(x: 12_000, y: -20_000)) }
    }

    func testRecenterRejectsPendingExplosion() throws {
        var world = try startedWorld()
        try world.queueExplosion(ExplosionInput(center: focus, radius: 4, power: 100))
        assertWorldThrows(.commandsPending, &world) { _ = try $0.recenter(on: CellPosition(x: 12_000, y: -20_000)) }
        XCTAssertEqual(world.simulation.pendingExplosions.count, 1, "the rejected jump keeps the queued explosion")
        _ = try world.advance(focus: focus)
        XCTAssertTrue(world.simulation.pendingExplosions.isEmpty)
        XCTAssertNoThrow(try world.recenter(on: CellPosition(x: 12_000, y: -20_000)))
    }

    func testEnqueueForCurrentOrLaterTickThrowsCommandTickNotNext() throws {
        var world = try startedWorld()
        for tick in [world.currentTick, world.currentTick + 2] {
            assertWorldThrows(.commandTickNotNext(tick), &world) {
                try $0.enqueue(SimulationCommand(tick: tick, position: self.focus, material: .sand))
            }
        }
    }

    func testNonResidentPositionThrowsPositionNotResident() throws {
        var world = try startedWorld()
        let far = CellPosition(x: 12_000, y: -20_000)
        assertWorldThrows(.positionNotResident(far), &world) {
            try $0.enqueue(SimulationCommand(tick: $0.currentTick + 1, position: far, material: .sand))
        }
        assertWorldThrows(.positionNotResident(far), &world) {
            _ = try $0.spawnProjectile(blueprint: RecipeRegistry.blueprintById["firebolt"]!, origin: far,
                                       target: self.focus)
        }
        assertWorldThrows(.positionNotResident(far), &world) { try $0.excavateSand(at: far) }
        assertWorldThrows(.positionNotResident(far), &world) {
            try $0.queueExplosion(ExplosionInput(center: far, radius: 4, power: 100))
        }
        let outside = CellPosition(x: -5, y: 5)
        assertWorldThrows(.positionNotResident(outside), &world) { try $0.excavateSand(at: outside) }
    }

    func testFocusOutsideWorldThrows() throws {
        var fresh = try StreamedWorld(seed: seed)
        var world = try startedWorld()
        for cell in [CellPosition(x: -1, y: -100), CellPosition(x: 16_384, y: -100),
                     CellPosition(x: 100, y: 0), CellPosition(x: 100, y: -32_769)] {
            assertWorldThrows(.focusOutsideWorld(cell), &fresh) { _ = try $0.recenter(on: cell) }
            assertWorldThrows(.focusOutsideWorld(cell), &fresh) { _ = try $0.stream(focus: cell) }
            assertWorldThrows(.focusOutsideWorld(cell), &world) { _ = try $0.recenter(on: cell) }
        }
        let edge = CellPosition(x: 0, y: -1)
        var cornered = try StreamedWorld(seed: seed)
        _ = try cornered.recenter(on: edge)
        for cell in [CellPosition(x: -1, y: -1), CellPosition(x: 0, y: 0)] {
            assertWorldThrows(.focusOutsideWorld(cell), &cornered) { _ = try $0.advance(focus: cell) }
        }
    }

    func testFocusStepTooLargeThrows() throws {
        var world = try startedWorld()
        for (dx, dy) in [(9, 0), (0, 9), (-9, -9)] {
            let next = CellPosition(x: focus.x + dx, y: focus.y + dy)
            assertWorldThrows(.focusStepTooLarge(from: focus, to: next), &world) { _ = try $0.advance(focus: next) }
            assertWorldThrows(.focusStepTooLarge(from: focus, to: next), &world) { _ = try $0.stream(focus: next) }
        }
    }

    func testCeilingExceededThrowsBeforeMutation() throws {
        var world = try StreamedWorld(seed: seed, installBudgetPerTick: 4,
                                      ceilings: .init(generationChunks: 16, simulationChunks: 100, cells: 4_194_304),
                                      workers: 1)
        let before = WorldFingerprint(world)
        XCTAssertThrowsError(try world.recenter(on: focus)) { error in
            guard case .ceilingExceeded(let planned)? = error as? StreamedWorldError else {
                return XCTFail("expected ceilingExceeded, got \(error)")
            }
            XCTAssertEqual(planned.residentSimulationChunks, 169)
            XCTAssertEqual(planned.residentCells, 169 * 4_096)
        }
        XCTAssertEqual(WorldFingerprint(world), before)
        XCTAssertEqual(world.stats.allocatedSimulationChunks, 0)
    }
}
