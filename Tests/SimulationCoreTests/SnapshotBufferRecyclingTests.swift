import XCTest
@testable import SimBenchmark
@testable import SimulationCore
import WorldTestSupport

/// Chunk arrays recycle their spare buffers. A spare may be overwritten only
/// when nothing reads it, and must be released once its chunk stops being
/// copied, leaves memory or belongs to a finished run.
final class SnapshotBufferRecyclingTests: XCTestCase {
    private static let streamedSeed = DailyWorld.seed

    // MARK: Held snapshots

    func testHeldSnapshotStaysUnchangedOnOnePhasedWorker() throws {
        try assertHeldSnapshotStaysUnchanged(schedule: .singleWorker)
    }

    func testHeldSnapshotStaysUnchangedOnFourPhasedWorkers() throws {
        try assertHeldSnapshotStaysUnchanged(schedule: .phased(workers: 4))
    }

    func testHeldSnapshotsStayUnchangedWhenASleepingChunkIsWrittenAgain() throws {
        var run = try Fixture()
        var fresh = try Fixture(publishes: false)
        try run.advance(ticks: 10)
        try fresh.advance(ticks: 10)
        for _ in 0..<600 {
            if try run.buffers().isAwake == false { break }
            try run.advance(toggling: false)
            try fresh.advance(toggling: false)
        }
        XCTAssertFalse(try run.buffers().isAwake, "the chunk did not sleep within 600 ticks")

        var held: [(snapshot: SimulationSnapshot, contents: [ChunkPosition: Contents], digest: UInt64)] = []
        func hold() {
            let snapshot = run.simulation.snapshot
            held.append((snapshot, Contents.all(of: snapshot), snapshot.digest))
        }
        for _ in 0..<5 {
            try run.advance(toggling: false)
            try fresh.advance(toggling: false)
            hold()
        }
        for _ in 0..<10 {
            try run.advance()
            try fresh.advance()
            hold()
        }

        for entry in held {
            XCTAssertEqual(Contents.all(of: entry.snapshot), entry.contents)
            XCTAssertEqual(entry.snapshot.digest, entry.digest)
        }
        XCTAssertEqual(Contents.all(of: run.simulation.snapshot), Contents.all(of: fresh.simulation.snapshot))
    }

    func testARecreatedChunkMatchesAFreshRunAndLeavesHeldSnapshotsUnchanged() throws {
        var run = try Fixture()
        var fresh = try Fixture(publishes: false)
        try run.advance(ticks: 10)
        try fresh.advance(ticks: 10)
        let held = run.simulation.snapshot
        let expected = Contents.all(of: held)

        let occupied = try run.occupiedCells()
        try run.clear(occupied)
        try fresh.clear(occupied)
        for _ in 0..<5 {
            if run.simulation.chunkBuffersForTesting(at: Fixture.chunk) == nil { break }
            try run.advance(toggling: false)
            try fresh.advance(toggling: false)
        }
        XCTAssertNil(run.simulation.chunkBuffersForTesting(at: Fixture.chunk), "the chunk was not freed")

        try run.layFloor()
        try fresh.layFloor()
        try run.advance(ticks: 10)
        try fresh.advance(ticks: 10)

        XCTAssertEqual(Contents.all(of: held), expected)
        let recreated = Contents.all(of: run.simulation.snapshot)
        XCTAssertNotNil(recreated[Fixture.chunk])
        XCTAssertEqual(recreated, Contents.all(of: fresh.simulation.snapshot))
    }

    func testAReinstalledStreamedChunkMatchesAFreshRunAndLeavesEvictedContentUnchanged() throws {
        var run = try StreamedFixture(seed: Self.streamedSeed)
        var fresh = try StreamedFixture(seed: Self.streamedSeed, publishes: false)
        try run.advance(ticks: 10)
        try fresh.advance(ticks: 10)
        let held = run.world.snapshot
        let expected = Contents.all(of: held)

        try run.evict()
        try fresh.evict()
        let evicted = try XCTUnwrap(run.world.store.chunk(at: run.chunk))
        XCTAssertEqual(Contents(evicted), expected[run.chunk])

        try run.returnToStart()
        try fresh.returnToStart()
        try run.advance(ticks: 10)
        try fresh.advance(ticks: 10)

        XCTAssertEqual(Contents.all(of: held), expected)
        XCTAssertEqual(Contents(evicted), expected[run.chunk])
        XCTAssertEqual(Contents.all(of: run.world.snapshot), Contents.all(of: fresh.world.snapshot))
    }

    // MARK: Recycling

    func testAnAwakeChunkCyclesItsBuffersWithoutAllocating() throws {
        var run = try Fixture()
        try run.advance(ticks: 60)
        XCTAssertEqual(try run.buffers().cellsSpares.count, 2)
        let spare = try run.buffers().cellsSpares[0]
        let spareIdentity = ObjectIdentifier(try XCTUnwrap(spare.object))

        let meter = try makeMeter()
        defer { meter.remove() }
        var watched: UInt64 = 0
        var liveIdentities: Set<ObjectIdentifier> = []
        var recycled = false
        for _ in 0..<120 {
            watched += try meter.count { try run.advance() }.watchedAllocations
            let buffers = try run.buffers()
            XCTAssertTrue(buffers.isAwake)
            liveIdentities.insert(buffers.liveCellsIdentity)
            if spare.object != nil, buffers.liveCellsIdentity == spareIdentity { recycled = true }
        }

        XCTAssertTrue(recycled, "a spare never became the live buffer again")
        XCTAssertLessThanOrEqual(liveIdentities.count, 3)
        XCTAssertLessThanOrEqual(watched, 8)
    }

    func testRecyclingABufferLeavesTheCellsAReaderKeptUnchanged() throws {
        var run = try Fixture()
        try run.advance(ticks: 10)
        XCTAssertEqual(try run.buffers().cellsSpares.count, 2)

        // Keep only the inner cells array of one publish.
        let kept: [Material]
        let keptIdentity: ObjectIdentifier
        let spare: Simulation.WeakObjectReference
        do {
            let snapshot = run.simulation.snapshot
            let chunk = try XCTUnwrap(snapshot.chunk(at: Fixture.chunk))
            kept = chunk.cells
            keptIdentity = chunk.cellsBuffer.bufferIdentity
            run.ring.append(snapshot)
            try run.advance()
            spare = try XCTUnwrap(try run.buffers().cellsSpares.first {
                $0.object.map(ObjectIdentifier.init) == keptIdentity
            }, "the published buffer did not become a spare")
        }
        let expected = kept.map { $0 }
        run.ring.removeAll()

        var recycled = false
        for _ in 0..<6 where !recycled {
            try run.advance()
            guard spare.object != nil, try run.buffers().liveCellsIdentity == keptIdentity else { continue }
            recycled = true
            let live = try XCTUnwrap(run.simulation.snapshot.chunk(at: Fixture.chunk)).cells
            live.withUnsafeBufferPointer { current in
                kept.withUnsafeBufferPointer { old in
                    XCTAssertNotEqual(current.baseAddress, old.baseAddress)
                }
            }
        }

        XCTAssertTrue(recycled, "the kept publish's buffer was never recycled")
        XCTAssertEqual(kept, expected)
    }

    // MARK: Release

    func testASleepingChunkReleasesItsSpares() throws {
        var run = try Fixture()
        try run.advance(ticks: 10)
        XCTAssertTrue(try run.buffers().isAwake)
        XCTAssertGreaterThanOrEqual(try run.buffers().allSpares.count, 4)
        try run.finishOnAnEmptyWrite()

        for _ in 0..<600 {
            if try run.buffers().isAwake == false { break }
            try run.advance(toggling: false)
        }
        XCTAssertFalse(try run.buffers().isAwake, "the chunk did not sleep within 600 ticks")
        // The phased pass held the chunk writable through the tick that put it
        // to sleep, so it keeps its spares until the first tick it sleeps
        // through, which writes nothing.
        let spares = try run.buffers().allSpares
        XCTAssertGreaterThanOrEqual(spares.count, 4)
        try run.advance(toggling: false)
        XCTAssertEqual(try run.buffers().allSpares.count, 0)

        run.ring.removeAll()
        try run.advance(toggling: false)
        assertReleased(spares)
    }

    func testAnAsleepNeighbourOfAnAwakeChunkKeepsItsSparesUntilBothRest() throws {
        let neighbour = ChunkPosition(x: 1, y: 0)
        var run = try Fixture(schedule: .phased(workers: 4), floorChunks: [Fixture.chunk, neighbour])
        try run.advance(ticks: 60)
        XCTAssertFalse(try run.buffers(at: neighbour).isAwake)
        XCTAssertGreaterThanOrEqual(try run.buffers(at: neighbour).allSpares.count, 4)

        let meter = try makeMeter()
        defer { meter.remove() }
        var watched: UInt64 = 0
        for _ in 0..<60 {
            watched += try meter.count { try run.advance() }.watchedAllocations
        }
        XCTAssertLessThanOrEqual(watched, 8)
        meter.remove()

        try run.finishOnAnEmptyWrite()
        var spares: [Simulation.WeakObjectReference] = []
        for _ in 0..<600 {
            let held = try run.buffers().allSpares + run.buffers(at: neighbour).allSpares
            if held.isEmpty { break }
            spares = held
            try run.advance(toggling: false)
        }
        XCTAssertFalse(try run.buffers().isAwake)
        XCTAssertEqual(try run.buffers().allSpares.count, 0, "not released within 600 ticks")
        XCTAssertEqual(try run.buffers(at: neighbour).allSpares.count, 0, "not released within 600 ticks")
        XCTAssertGreaterThanOrEqual(spares.count, 8)

        run.ring.removeAll()
        try run.advance(toggling: false)
        assertReleased(spares)
    }

    func testADeallocatedChunkReleasesItsSpares() throws {
        var run = try Fixture()
        try run.advance(ticks: 10)
        let spares = try run.buffers().allSpares
        XCTAssertGreaterThanOrEqual(spares.count, 4)

        try run.clear(try run.occupiedCells())
        for _ in 0..<4 {
            if run.simulation.chunkBuffersForTesting(at: Fixture.chunk) == nil { break }
            try run.advance(toggling: false)
        }
        XCTAssertNil(run.simulation.chunkBuffersForTesting(at: Fixture.chunk), "not freed within 5 ticks")

        run.ring.removeAll()
        try run.advance(toggling: false)
        assertReleased(spares)
    }

    func testAnEvictedChunkReleasesItsSpares() throws {
        var run = try StreamedFixture(seed: Self.streamedSeed)
        try run.advance(ticks: 10)
        let spares = try XCTUnwrap(run.world.simulation.chunkBuffersForTesting(at: run.chunk)).allSpares
        XCTAssertGreaterThanOrEqual(spares.count, 4)

        run.ring.removeAll()
        try run.evict()
        XCTAssertFalse(run.world.isResident(run.chunk))
        XCTAssertNil(run.world.simulation.chunkBuffersForTesting(at: run.chunk))

        _ = try run.world.advance(focus: run.farFocus)
        assertReleased(spares)
    }

    func testANewRunDoesNotKeepTheOldRunsBuffers() throws {
        var run = try Fixture()
        try run.advance(ticks: 10)
        let spares = try run.buffers().allSpares
        XCTAssertGreaterThanOrEqual(spares.count, 4)

        run = try Fixture()
        try run.advance(ticks: 10)

        assertReleased(spares)
    }

    // MARK: Determinism

    func testRecyclingMatchesARunThatNeverRecyclesOnOnePhasedWorker() throws {
        try assertMatchesARunThatNeverRecycles(schedule: .singleWorker)
    }

    func testRecyclingMatchesARunThatNeverRecyclesOnFourPhasedWorkers() throws {
        try assertMatchesARunThatNeverRecycles(schedule: .phased(workers: 4))
    }

    // MARK: Assertions

    private func assertHeldSnapshotStaysUnchanged(schedule: SimulationSchedule) throws {
        var run = try Fixture(schedule: schedule)
        // Water poured at the chunk's right edge keeps a second chunk busy.
        let pour = CellPosition(x: Simulation.chunkWidth - 1, y: 20)
        for _ in 0..<20 { try run.advance(pouring: pour) }
        XCTAssertGreaterThanOrEqual(try run.buffers().allSpares.count, 4)

        let held = run.simulation.snapshot
        let expected = Contents.all(of: held)
        let digest = held.digest
        for _ in 0..<10 { try run.advance(pouring: pour) }

        XCTAssertGreaterThanOrEqual(expected.count, 2)
        XCTAssertEqual(Contents.all(of: held), expected)
        XCTAssertEqual(held.digest, digest)
        XCTAssertNotEqual(Contents.all(of: run.simulation.snapshot), expected)
    }

    private func assertMatchesARunThatNeverRecycles(schedule: SimulationSchedule) throws {
        var recycling = Simulation(seed: 42, schedule: schedule)
        var keeping = Simulation(seed: 42, schedule: schedule)
        var ring: [SimulationSnapshot] = []
        var everySnapshot: [SimulationSnapshot] = []
        var spares: [ChunkPosition: [Simulation.WeakObjectReference]] = [:]
        var recycled = false
        let meter = try makeMeter()
        defer { meter.remove() }

        for tick in UInt64(1)...300 {
            for command in Self.basinCommands(tick: tick) {
                try recycling.enqueue(command)
                try keeping.enqueue(command)
            }
            try recycling.advance()
            ring = Array((ring + [recycling.snapshot]).suffix(2))

            var published: SimulationSnapshot?
            let watched = try meter.count {
                try keeping.advance()
                published = keeping.snapshot
            }.watchedAllocations
            let oracle = try XCTUnwrap(published)
            everySnapshot.append(oracle)
            if tick > 60 {
                let dirty = keeping.incrementalSnapshot.dirty.count
                XCTAssertGreaterThan(dirty, 0, "tick \(tick)")
                XCTAssertGreaterThanOrEqual(watched, UInt64(4 * dirty), "tick \(tick)")
            }

            let current = try XCTUnwrap(ring.last)
            XCTAssertEqual(current.digest, oracle.digest, "tick \(tick)")
            XCTAssertEqual(Contents.all(of: current), Contents.all(of: oracle), "tick \(tick)")

            for chunk in current.fullChunks {
                let buffers = try XCTUnwrap(recycling.chunkBuffersForTesting(at: chunk.position))
                if spares[chunk.position, default: []].contains(where: {
                    $0.object.map(ObjectIdentifier.init) == buffers.liveCellsIdentity
                }) {
                    recycled = true
                }
                spares[chunk.position] = buffers.cellsSpares
            }
        }
        XCTAssertTrue(recycled, "the retaining run never recycled a buffer")
    }

    private func assertReleased(_ spares: [Simulation.WeakObjectReference],
                                file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(spares.filter { $0.object != nil }.count, 0, "spares still alive", file: file, line: line)
    }

    private func makeMeter() throws -> AllocationMeter {
        let meter = try AllocationMeter()
        try meter.verifyChunkArrayCalibration(cellCount: Simulation.chunkWidth * Simulation.chunkWidth)
        return meter
    }

    /// A walled basin across two chunks with water, sand and fire poured in.
    private static func basinCommands(tick: UInt64) -> [SimulationCommand] {
        func command(_ x: Int, _ y: Int, _ material: Material) -> SimulationCommand {
            SimulationCommand(tick: tick, position: CellPosition(x: x, y: y), material: material)
        }
        if tick == 1 {
            return (40...90).map { command($0, 2, .solid) }
                + (3...22).flatMap { [command(40, $0, .solid), command(90, $0, .solid)] }
        }
        var commands = [command(64, 20, .water)]
        if tick % 3 == 0 { commands.append(command(50, 20, .sand)) }
        if tick % 7 == 0 { commands.append(command(80, 20, .fire)) }
        return commands
    }

    // MARK: Fixtures

    /// A deep copy of the four arrays of one published chunk.
    private struct Contents: Equatable {
        let cells: [Material]
        let thermalStates: [ThermalCellState]
        let velocityYQ8: [Int32]
        let travelRemainderQ8: [Int32]

        init(_ chunk: ChunkSnapshot) {
            cells = chunk.cells.map { $0 }
            thermalStates = chunk.thermalStates.map { $0 }
            velocityYQ8 = chunk.velocityYQ8.map { $0 }
            travelRemainderQ8 = chunk.travelRemainderQ8.map { $0 }
        }

        static func all(of snapshot: SimulationSnapshot) -> [ChunkPosition: Contents] {
            Dictionary(uniqueKeysWithValues: snapshot.fullChunks.map { ($0.position, Contents($0)) })
        }
    }

    /// The write that keeps a chunk dirty: sand on even ticks, empty on odd.
    private static func toggled(tick: UInt64) -> Material {
        tick % 2 == 0 ? .sand : .empty
    }

    /// A floor across a chunk and one cell above it toggled every tick. When it
    /// publishes, it retains snapshots the way the app does.
    private struct Fixture {
        static let chunk = ChunkPosition(x: 0, y: 0)
        static let toggle = CellPosition(x: 10, y: 10)

        var simulation: Simulation
        /// The last two publishes, as the app holds them: front and back, and a
        /// main-thread copy one tick behind, which is the back one.
        var ring: [SimulationSnapshot] = []
        private let floorChunks: [ChunkPosition]
        /// False for a fresh run: nothing shares its buffers, so it never
        /// recycles one.
        private let publishes: Bool

        init(schedule: SimulationSchedule = .singleWorker, floorChunks: [ChunkPosition] = [Fixture.chunk],
             publishes: Bool = true) throws {
            simulation = Simulation(seed: 42, schedule: schedule)
            self.floorChunks = floorChunks
            self.publishes = publishes
            try layFloor()
        }

        func buffers(at position: ChunkPosition = Fixture.chunk) throws -> Simulation.ChunkBuffersForTesting {
            try XCTUnwrap(simulation.chunkBuffersForTesting(at: position))
        }

        /// Queues the floor for the next tick and runs that tick.
        mutating func layFloor() throws {
            for chunk in floorChunks {
                for x in 0..<Simulation.chunkWidth {
                    try enqueue(.solid, at: CellPosition(x: chunk.x * Simulation.chunkWidth + x, y: 0))
                }
            }
            try advance(toggling: false)
        }

        mutating func advance(ticks: Int) throws {
            for _ in 0..<ticks { try advance() }
        }

        mutating func advance(toggling: Bool = true, pouring water: CellPosition? = nil) throws {
            if toggling {
                try enqueue(SnapshotBufferRecyclingTests.toggled(tick: simulation.currentTick + 1), at: Self.toggle)
            }
            if let water {
                try enqueue(.water, at: water)
            }
            try simulation.advance()
            guard publishes else { return }
            ring = Array((ring + [simulation.snapshot]).suffix(2))
            _ = simulation.incrementalSnapshot
            _ = simulation.takeDirtyChunks()
            _ = simulation.takeRemovedChunks()
        }

        /// Leaves the toggled cell's last write `.empty`, so no grain is left
        /// falling from it.
        mutating func finishOnAnEmptyWrite() throws {
            if SnapshotBufferRecyclingTests.toggled(tick: simulation.currentTick) != .empty {
                try advance()
            }
        }

        /// Every occupied cell of the chunk as last published.
        func occupiedCells() throws -> [CellPosition] {
            let chunk = try XCTUnwrap(ring.last?.chunk(at: Self.chunk))
            let width = Simulation.chunkWidth
            return chunk.cells.indices.filter { chunk.cells[$0] != .empty }.map {
                CellPosition(x: Self.chunk.x * width + $0 % width, y: Self.chunk.y * width + $0 / width)
            }
        }

        /// Empties `cells` in one tick.
        mutating func clear(_ cells: [CellPosition]) throws {
            for cell in cells {
                try enqueue(.empty, at: cell)
            }
            try advance(toggling: false)
        }

        private mutating func enqueue(_ material: Material, at position: CellPosition) throws {
            try simulation.enqueue(SimulationCommand(tick: simulation.currentTick + 1, position: position,
                                                     material: material))
        }
    }

    /// A streamed world at its spawn with one cell of the focus chunk toggled
    /// every tick.
    private struct StreamedFixture {
        var world: StreamedWorld
        var ring: [SimulationSnapshot] = []
        let chunk: ChunkPosition
        let farFocus: CellPosition
        private let focus: CellPosition
        private let toggle: CellPosition
        private let publishes: Bool

        init(seed: UInt64, publishes: Bool = true) throws {
            world = try StreamedWorld(seed: seed, workers: 1)
            let spawn = try StreamedRun.startPosition(.spawnPad, generator: StreamedWorldGenerator(seed: seed))
            focus = StreamedRun.focus(forCameraCenter: spawn)
            chunk = ChunkPosition(cell: focus)
            let width = Simulation.chunkWidth
            toggle = CellPosition(x: chunk.x * width + width / 2, y: chunk.y * width + width / 2)
            let distance = 40 * width
            let isWest = focus.x < StreamedWorld.worldCells.maxX / 2
            farFocus = CellPosition(x: isWest ? focus.x + distance : focus.x - distance, y: focus.y)
            self.publishes = publishes
            _ = try world.recenter(on: focus)
        }

        mutating func advance(ticks: Int) throws {
            for _ in 0..<ticks {
                let tick = world.currentTick + 1
                try world.enqueue(SimulationCommand(tick: tick, position: toggle,
                                                    material: SnapshotBufferRecyclingTests.toggled(tick: tick)))
                _ = try world.advance(focus: focus)
                if publishes {
                    ring = Array((ring + [world.snapshot]).suffix(2))
                }
            }
        }

        /// Jumps far enough to evict the chunk, without a tick.
        mutating func evict() throws {
            _ = try world.recenter(on: farFocus)
            XCTAssertFalse(world.isResident(chunk), "the chunk was not evicted")
        }

        mutating func returnToStart() throws {
            _ = try world.recenter(on: focus)
            XCTAssertTrue(world.isResident(chunk), "the chunk was not reinstalled")
        }
    }
}
