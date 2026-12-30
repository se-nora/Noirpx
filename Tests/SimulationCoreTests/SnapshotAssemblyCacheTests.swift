import Foundation
import WorldTestSupport
import XCTest
@testable import SimBenchmark
@testable import SimulationCore

/// What the reader thread of `testHeldSnapshotDigestIsStableWhileTheSimulationWrites`
/// saw, behind a lock.
private final class DigestReader: @unchecked Sendable {
    private let lock = NSLock()
    private var stopRequested = false
    private var readCount = 0
    private var mismatchCount = 0

    var shouldStop: Bool { lock.withLock { stopRequested } }
    func stop() { lock.withLock { stopRequested = true } }
    func record(matches: Bool) {
        lock.withLock {
            readCount += 1
            if !matches { mismatchCount += 1 }
        }
    }
    var reads: Int { lock.withLock { readCount } }
    var mismatches: Int { lock.withLock { mismatchCount } }
}

/// `Simulation.snapshot` keeps the last built chunk dictionary and key set and
/// publishes them again. After every path that changes the live chunk set, on
/// copies sharing the cache, and while a reader holds an older snapshot, the
/// published chunks equal the live chunks in (chunkY, chunkX) order.
final class SnapshotAssemblyCacheTests: XCTestCase {
    private static func isOrdered(_ left: ChunkPosition, _ right: ChunkPosition) -> Bool {
        left.y == right.y ? left.x < right.x : left.y < right.y
    }

    /// A cell inside `chunk` at local (`x`, `y`).
    private func cell(in chunk: ChunkPosition, x: Int = 3, y: Int = 3) -> CellPosition {
        CellPosition(x: chunk.x * SimulationGrid.chunkSize + x, y: chunk.y * SimulationGrid.chunkSize + y)
    }

    /// The live chunks of `simulation` found by asking each position of its
    /// world rect and `outside` for live content, independent of the cache.
    private func livePositions(of simulation: Simulation, outside: [ChunkPosition] = []) -> Set<ChunkPosition> {
        var live: Set<ChunkPosition> = []
        for y in simulation.worldRect.y {
            for x in simulation.worldRect.x where simulation.residentChunkContent(at: ChunkPosition(x: x, y: y)) != nil {
                live.insert(ChunkPosition(x: x, y: y))
            }
        }
        for position in outside where simulation.residentChunkContent(at: position) != nil {
            live.insert(position)
        }
        return live
    }

    /// The snapshot's keys and the incremental snapshot's keys are `expected`,
    /// which is the live set; full chunks come in (chunkY, chunkX) order and
    /// every entry shares the live chunk's buffers.
    private func assertPublishes(_ expected: Set<ChunkPosition>, _ simulation: Simulation,
                                 file: StaticString = #filePath, line: UInt = #line) {
        let outside = expected.filter { !simulation.worldRect.contains($0) }
        XCTAssertEqual(livePositions(of: simulation, outside: Array(outside)), expected,
                       "test expectation is the live set", file: file, line: line)
        XCTAssertEqual(simulation.allocatedChunkCount, expected.count, file: file, line: line)
        let snapshot = simulation.snapshot
        XCTAssertEqual(snapshot.chunks.fullKeys, expected, file: file, line: line)
        XCTAssertEqual(snapshot.chunks.allCount, expected.count, file: file, line: line)
        XCTAssertEqual(snapshot.chunks.fullChunks.map(\.position), expected.sorted(by: Self.isOrdered),
                       file: file, line: line)
        for position in expected {
            guard let entry = snapshot.chunks.chunk(at: position),
                  let live = simulation.residentChunkContent(at: position) else {
                XCTFail("no entry or live chunk at \(position)", file: file, line: line)
                continue
            }
            XCTAssertTrue(entry.sharesStorage(with: live), "\(position) is stale", file: file, line: line)
        }
        XCTAssertEqual(simulation.incrementalSnapshot.allKeys, expected, file: file, line: line)
    }

    // MARK: - Live-set mutations

    func testAllocationByWriteJoinsThePublishedSet() {
        var simulation = Simulation(seed: 1)
        assertPublishes([], simulation)
        let first = ChunkPosition(x: 0, y: 0)
        let second = ChunkPosition(x: 2, y: -1)
        simulation.set(.solid, at: cell(in: first))
        assertPublishes([first], simulation)
        simulation.set(.solid, at: cell(in: second))
        assertPublishes([first, second], simulation)
    }

    func testDeallocationByClearingLeavesThePublishedSet() {
        var simulation = Simulation(seed: 2)
        let kept = ChunkPosition(x: -1, y: 0)
        let cleared = ChunkPosition(x: 1, y: 1)
        simulation.set(.solid, at: cell(in: kept))
        simulation.set(.solid, at: cell(in: cleared))
        assertPublishes([kept, cleared], simulation)
        simulation.set(.empty, at: cell(in: cleared))
        assertPublishes([kept], simulation)
        XCTAssertNil(simulation.snapshot.chunks.chunk(at: cleared))
    }

    func testOverflowChunkInsertAndRemove() {
        var simulation = Simulation(seed: 3)
        let inRect = ChunkPosition(x: 0, y: 0)
        let overflow = ChunkPosition(x: 20, y: -30)
        XCTAssertFalse(simulation.worldRect.contains(overflow))
        simulation.set(.solid, at: cell(in: inRect))
        assertPublishes([inRect], simulation)
        simulation.set(.solid, at: cell(in: overflow))
        assertPublishes([inRect, overflow], simulation)
        simulation.set(.empty, at: cell(in: overflow))
        assertPublishes([inRect], simulation)
    }

    func testPhasedCommitChangesThePublishedSet() throws {
        var simulation = Simulation(seed: 77, schedule: try .phased(workers: 4))
        // Grains on chunk corners fall into provisional chunks and leave
        // their writable chunks empty.
        for chunkX in [-2, 0, 2] {
            for chunkY in [-2, 0] {
                try simulation.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: chunkX * 64, y: chunkY * 64),
                                                         material: .sand))
            }
        }
        var previous = livePositions(of: simulation)
        assertPublishes(previous, simulation)
        var changes = 0
        var sawProvisional = false
        for _ in 0..<6 {
            try simulation.advance()
            sawProvisional = sawProvisional || simulation.phasedDiagnostics.provisionalEntryCount > 0
            let live = livePositions(of: simulation)
            if live != previous { changes += 1 }
            previous = live
            assertPublishes(live, simulation)
        }
        XCTAssertTrue(sawProvisional, "a provisional chunk must be committed")
        XCTAssertGreaterThan(changes, 0, "the live set must change")
    }

    func testInstallingEvictingAndReinstallingResidentChunks() throws {
        var simulation = try Simulation(seed: 5, streamingWorldRect: ChunkRegion(x: 0...3, y: -4 ... -1), workers: 1)
        let generator = StreamedWorldGenerator(seed: DailyWorld.seed)
        let positions = [ChunkPosition(x: 0, y: -1), ChunkPosition(x: 3, y: -4), ChunkPosition(x: 1, y: -2)]
        var installed: Set<ChunkPosition> = []
        for position in positions {
            try simulation.installResidentChunk(generator.simulationChunkContent(at: position), externallyModified: false)
            installed.insert(position)
            assertPublishes(installed, simulation)
        }
        let evicted = ChunkPosition(x: 3, y: -4)

        // Evict, build, then reinstall: the build in between drops the entry.
        var removed = try simulation.removeResidentChunk(at: evicted)
        installed.remove(evicted)
        assertPublishes(installed, simulation)
        try simulation.installResidentChunk(try XCTUnwrap(removed.content), externallyModified: false)
        installed.insert(evicted)
        assertPublishes(installed, simulation)
        XCTAssertEqual(simulation.snapshot.chunks.chunk(at: evicted)?.cells, removed.content?.cells)

        // Evict and reinstall with no build between: the set is unchanged but
        // the chunk is new.
        removed = try simulation.removeResidentChunk(at: evicted)
        try simulation.installResidentChunk(try XCTUnwrap(removed.content), externallyModified: false)
        assertPublishes(installed, simulation)

        try simulation.advance(activeChunks: ChunkRegion(x: 0...0, y: -1 ... -1))
        assertPublishes(livePositions(of: simulation), simulation)
    }

    // MARK: - Copies sharing the cache

    private struct Fork {
        var a: Simulation
        var b: Simulation
        var twinA: Simulation
        var twinB: Simulation
        let expectedA: Set<ChunkPosition>
        let expectedB: Set<ChunkPosition>
    }

    private let shared = ChunkPosition(x: 0, y: 0)
    private let onlyA = ChunkPosition(x: 1, y: 0)
    private let alsoA = ChunkPosition(x: 2, y: 0)
    private let onlyB = ChunkPosition(x: -1, y: 0)

    /// Two copies of one built base, each with a different chunk allocated
    /// afterwards (equal counts, different sets), and an uncopied twin of
    /// each. With `deallocating`, copy A allocates two chunks, builds, and
    /// clears one of them again.
    private func fork(deallocating: Bool) -> Fork {
        func base(_ simulation: inout Simulation) {
            simulation.set(.solid, at: cell(in: shared))
        }
        func opsA(_ simulation: inout Simulation) {
            simulation.set(.solid, at: cell(in: onlyA))
            guard deallocating else { return }
            simulation.set(.solid, at: cell(in: alsoA))
            _ = simulation.snapshot
            simulation.set(.empty, at: cell(in: onlyA))
        }
        func opsB(_ simulation: inout Simulation) {
            simulation.set(.solid, at: cell(in: onlyB))
        }
        var origin = Simulation(seed: 21)
        base(&origin)
        _ = origin.snapshot
        var a = origin
        var b = origin
        opsA(&a)
        opsB(&b)
        var twinA = Simulation(seed: 21)
        base(&twinA)
        opsA(&twinA)
        var twinB = Simulation(seed: 21)
        base(&twinB)
        opsB(&twinB)
        return Fork(a: a, b: b, twinA: twinA, twinB: twinB,
                    expectedA: deallocating ? [shared, alsoA] : [shared, onlyA], expectedB: [shared, onlyB])
    }

    private func assertBuilds(_ order: String, deallocating: Bool, file: StaticString = #filePath, line: UInt = #line) {
        let fork = fork(deallocating: deallocating)
        XCTAssertEqual(fork.expectedA.count, fork.expectedB.count, file: file, line: line)
        for copy in order {
            let (simulation, twin, expected) = copy == "A"
                ? (fork.a, fork.twinA, fork.expectedA) : (fork.b, fork.twinB, fork.expectedB)
            let snapshot = simulation.snapshot
            let reference = twin.snapshot
            XCTAssertEqual(snapshot.digest, reference.digest, "\(order) build \(copy)", file: file, line: line)
            XCTAssertEqual(snapshot.chunks.fullKeys, reference.chunks.fullKeys, file: file, line: line)
            XCTAssertEqual(snapshot, reference, file: file, line: line)
            assertPublishes(expected, simulation, file: file, line: line)
        }
    }

    func testCopiesWithDifferentNewChunksBuildCorrectlyInEitherOrder() {
        assertBuilds("ABA", deallocating: false)
        assertBuilds("BAB", deallocating: false)
    }

    func testCopiesWithADeallocationAndAnAllocationBuildCorrectlyInEitherOrder() {
        assertBuilds("ABA", deallocating: true)
        assertBuilds("BAB", deallocating: true)
    }

    private let overflowOnlyA = ChunkPosition(x: 20, y: -30)

    /// Like `fork(deallocating: false)`, but copy A allocates an overflow
    /// chunk (outside the world rect) and copy B an in-rect chunk.
    private func forkWithOverflow() -> Fork {
        func base(_ simulation: inout Simulation) {
            simulation.set(.solid, at: cell(in: shared))
        }
        func opsA(_ simulation: inout Simulation) {
            simulation.set(.solid, at: cell(in: overflowOnlyA))
        }
        func opsB(_ simulation: inout Simulation) {
            simulation.set(.solid, at: cell(in: onlyB))
        }
        var origin = Simulation(seed: 22)
        base(&origin)
        _ = origin.snapshot
        var a = origin
        var b = origin
        opsA(&a)
        opsB(&b)
        var twinA = Simulation(seed: 22)
        base(&twinA)
        opsA(&twinA)
        var twinB = Simulation(seed: 22)
        base(&twinB)
        opsB(&twinB)
        return Fork(a: a, b: b, twinA: twinA, twinB: twinB,
                    expectedA: [shared, overflowOnlyA], expectedB: [shared, onlyB])
    }

    private func assertBuildsWithOverflow(_ order: String, file: StaticString = #filePath, line: UInt = #line) {
        let fork = forkWithOverflow()
        XCTAssertFalse(fork.a.worldRect.contains(overflowOnlyA), file: file, line: line)
        for copy in order {
            let (simulation, twin, expected) = copy == "A"
                ? (fork.a, fork.twinA, fork.expectedA) : (fork.b, fork.twinB, fork.expectedB)
            let snapshot = simulation.snapshot
            let reference = twin.snapshot
            XCTAssertEqual(snapshot.digest, reference.digest, "\(order) build \(copy)", file: file, line: line)
            XCTAssertEqual(snapshot.chunks.fullKeys, reference.chunks.fullKeys, file: file, line: line)
            XCTAssertEqual(snapshot, reference, file: file, line: line)
            assertPublishes(expected, simulation, file: file, line: line)
        }
    }

    func testCopiesWithAnOverflowChunkAndAnInRectChunkBuildCorrectlyInEitherOrder() {
        assertBuildsWithOverflow("ABA")
        assertBuildsWithOverflow("BAB")
    }

    // MARK: - Build order and skipped builds

    func testWriteAfterTheDirtyDrainNeverLeavesAStaleEntry() {
        func ops(_ simulation: inout Simulation) {
            simulation.set(.solid, at: cell(in: shared))
            simulation.set(.solid, at: cell(in: onlyA))
            _ = simulation.snapshot
            XCTAssertEqual(simulation.takeDirtyChunks(), [shared, onlyA])
            simulation.set(.sand, at: cell(in: shared, x: 9, y: 9))
        }
        var simulation = Simulation(seed: 31)
        var twin = Simulation(seed: 31)
        ops(&simulation)
        ops(&twin)
        let snapshot = simulation.snapshot
        let reference = twin.snapshot
        XCTAssertEqual(snapshot.chunks.dirty.map(\.position), [shared])
        XCTAssertEqual(snapshot.chunks.chunk(at: shared)?.cells[9 * SimulationGrid.chunkSize + 9], .sand)
        XCTAssertEqual(snapshot.digest, reference.digest)
        XCTAssertEqual(snapshot, reference)
        assertPublishes([shared, onlyA], simulation)
    }

    func testIncrementalSnapshotLeavesTheSharedCacheUntouchedAcrossALiveSetChange() {
        func base(_ simulation: inout Simulation) {
            simulation.set(.solid, at: cell(in: shared))
        }
        func change(_ simulation: inout Simulation) {
            simulation.set(.solid, at: cell(in: onlyA))
        }
        var simulation = Simulation(seed: 32)
        var twin = Simulation(seed: 32)
        var untouchedTwin = Simulation(seed: 32)
        base(&simulation)
        base(&twin)
        base(&untouchedTwin)
        let held = simulation.snapshot
        let sibling = simulation
        change(&simulation)
        change(&twin)

        let first = simulation.incrementalSnapshot
        let second = simulation.incrementalSnapshot
        XCTAssertEqual(first.allKeys, [shared, onlyA])
        XCTAssertEqual(second.allKeys, first.allKeys)
        XCTAssertEqual(held.chunks.fullKeys, [shared])

        XCTAssertEqual(sibling.snapshot, untouchedTwin.snapshot)
        assertPublishes([shared], sibling)
        let snapshot = simulation.snapshot
        let reference = twin.snapshot
        XCTAssertEqual(snapshot.digest, reference.digest)
        XCTAssertEqual(snapshot, reference)
        assertPublishes([shared, onlyA], simulation)
        XCTAssertEqual(simulation.incrementalSnapshot.allKeys, [shared, onlyA])
    }

    func testIncrementalSnapshotFirstAfterALiveSetChange() {
        var simulation = Simulation(seed: 4)
        let first = ChunkPosition(x: 0, y: 0)
        let second = ChunkPosition(x: 0, y: 1)
        simulation.set(.solid, at: cell(in: first))
        _ = simulation.snapshot
        simulation.set(.solid, at: cell(in: second))
        XCTAssertEqual(simulation.incrementalSnapshot.allKeys, [first, second])
        XCTAssertEqual(simulation.incrementalSnapshot.dirty.map(\.position), [first, second])
        assertPublishes([first, second], simulation)
    }

    func testBuildsSkippedForSeveralTicksMatchAnUncopiedTwin() throws {
        // One grain at the bottom of chunk (0, 0) falls out of it, so the live
        // set changes during the skipped ticks.
        var simulation = Simulation(seed: 11)
        var twin = Simulation(seed: 11)
        for target in [CellPosition(x: 5, y: 0), CellPosition(x: 40, y: 10)] {
            try simulation.enqueue(SimulationCommand(tick: 1, position: target, material: .sand))
            try twin.enqueue(SimulationCommand(tick: 1, position: target, material: .sand))
        }
        var liveSets: Set<Set<ChunkPosition>> = []
        for tick in 1...12 {
            try simulation.advance()
            try twin.advance()
            let reference = twin.snapshot
            liveSets.insert(reference.chunks.fullKeys)
            guard tick % 3 == 0 else { continue }
            let snapshot = simulation.snapshot
            XCTAssertEqual(snapshot.digest, reference.digest, "tick \(tick)")
            XCTAssertEqual(snapshot, reference, "tick \(tick)")
            assertPublishes(livePositions(of: simulation), simulation)
        }
        XCTAssertGreaterThan(liveSets.count, 1, "the live set must change")
    }

    func testRepeatedBuildInOneTickWritesNoEntry() throws {
        var simulation = try fallingSandWorld(seed: 6)
        try simulation.advance()
        let first = simulation.snapshot
        let second = simulation.snapshot
        XCTAssertFalse(first.chunks.fullKeys.isEmpty)
        XCTAssertEqual(first.chunks.fullKeys, second.chunks.fullKeys)
        for position in first.chunks.fullKeys {
            let entry = try XCTUnwrap(first.chunks.chunk(at: position))
            XCTAssertTrue(entry.sharesStorage(with: try XCTUnwrap(second.chunks.chunk(at: position))), "\(position)")
        }
    }

    func testRepeatedCleanBuildAllocatesNothing() throws {
        #if DEBUG
        throw XCTSkip("debug builds check the cache against a freshly built set")
        #else
        var simulation = try fallingSandWorld(seed: 7)
        try simulation.advance()
        _ = simulation.takeDirtyChunks()
        let first = simulation.snapshot
        XCTAssertFalse(first.chunks.fullKeys.isEmpty)
        let meter = try AllocationMeter()
        defer { meter.remove() }
        var second: SimulationSnapshot?
        let build = { second = simulation.snapshot }
        // Unless an earlier test in this process already did, the first run of
        // `build` makes the Swift runtime instantiate generic type metadata
        // for the value it replaces in `second`: one 48-byte allocation in the
        // test's own code, once per process. This uncounted window (also the
        // meter's first) takes it, so the next window counts only the build.
        _ = try meter.count(build)
        let counted = try meter.count(build)
        XCTAssertEqual(counted.callingThread, 0, "sizes \(meter.recordedSizes)")
        XCTAssertEqual(second, first)
        #endif
    }

    // MARK: - Held snapshots

    /// Sand over a solid floor across several chunks, plus solid anchors that
    /// keep chunk (0, 0) and (-1, -1) allocated.
    private func fallingSandWorld(seed: UInt64) throws -> Simulation {
        var simulation = Simulation(seed: seed)
        for x in stride(from: -60, to: 60, by: 7) {
            try simulation.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: 40), material: .sand))
            try simulation.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: -40), material: .sand))
        }
        for anchor in [CellPosition(x: 1, y: 1), CellPosition(x: -10, y: -10)] {
            try simulation.enqueue(SimulationCommand(tick: 1, position: anchor, material: .solid))
        }
        return simulation
    }

    /// Queues a write into chunk (0, 0) for the next tick: solid on even
    /// ticks, empty on odd ones, so every tick changes the chunk.
    private func queueToggle(into simulation: inout Simulation) throws {
        let tick = simulation.currentTick &+ 1
        try simulation.enqueue(SimulationCommand(tick: tick, position: CellPosition(x: 30, y: 50),
                                                 material: tick % 2 == 0 ? .solid : .empty))
    }

    func testHeldSnapshotUnchangedAfterNextTickWrites() throws {
        var simulation = try fallingSandWorld(seed: 8)
        try simulation.advance()
        let held = simulation.snapshot
        let digest = held.digest
        let cells = held.chunks.fullChunks.map(\.cells)
        let anchorChunk = ChunkPosition(x: 0, y: 0)
        let anchorCells = try XCTUnwrap(held.chunks.chunk(at: anchorChunk)).cells

        for _ in 0..<5 {
            try queueToggle(into: &simulation)
            try simulation.advance()
            _ = simulation.snapshot
        }

        XCTAssertEqual(held.digest, digest)
        XCTAssertEqual(held.chunks.fullChunks.map(\.cells), cells)
        XCTAssertEqual(held.chunks.chunk(at: anchorChunk)?.cells, anchorCells)
        XCTAssertNotEqual(simulation.snapshot.chunks.chunk(at: anchorChunk)?.cells, anchorCells,
                          "the live chunk must have changed")
    }

    func testHeldSnapshotDigestIsStableWhileTheSimulationWrites() throws {
        var simulation = try fallingSandWorld(seed: 9)
        try simulation.advance()
        let held = simulation.snapshot
        let digest = held.digest
        let reader = DigestReader()
        let finished = DispatchSemaphore(value: 0)
        let thread = Thread {
            repeat {
                reader.record(matches: held.digest == digest)
            } while !reader.shouldStop
            finished.signal()
        }
        thread.start()

        var retained: [SimulationSnapshot] = []
        for _ in 0..<300 {
            try queueToggle(into: &simulation)
            try simulation.advance()
            retained.append(simulation.snapshot)
            if retained.count > 2 { retained.removeFirst() }
        }
        reader.stop()
        finished.wait()

        XCTAssertGreaterThan(reader.reads, 0)
        XCTAssertEqual(reader.mismatches, 0)
        XCTAssertEqual(held.digest, digest)
        XCTAssertNotEqual(retained.last?.digest, digest, "the world must have changed")
    }

    // MARK: - Boundaries

    func testEmptyWorldPublishesNoChunks() throws {
        var simulation = Simulation(seed: 10)
        assertPublishes([], simulation)
        XCTAssertTrue(simulation.snapshot.chunks.dirty.isEmpty)
        try simulation.advance()
        assertPublishes([], simulation)
        XCTAssertEqual(simulation.snapshot, simulation.snapshot)
    }

    func testNegativeCoordinatesPublishInRowThenColumnOrder() {
        var simulation = Simulation(seed: 12)
        let positions = [ChunkPosition(x: 2, y: -2), ChunkPosition(x: -3, y: -2), ChunkPosition(x: -1, y: 5),
                         ChunkPosition(x: 5, y: -5), ChunkPosition(x: 0, y: -5), ChunkPosition(x: -20, y: -5),
                         ChunkPosition(x: -8, y: 7)]
        for position in positions {
            simulation.set(.solid, at: cell(in: position))
        }
        let expectedOrder = [ChunkPosition(x: -20, y: -5), ChunkPosition(x: 0, y: -5), ChunkPosition(x: 5, y: -5),
                             ChunkPosition(x: -3, y: -2), ChunkPosition(x: 2, y: -2), ChunkPosition(x: -1, y: 5),
                             ChunkPosition(x: -8, y: 7)]
        assertPublishes(Set(positions), simulation)
        let snapshot = simulation.snapshot
        XCTAssertEqual(snapshot.chunks.fullChunks.map(\.position), expectedOrder)
        XCTAssertEqual(snapshot.chunks.dirty.map(\.position), expectedOrder)
        XCTAssertEqual(simulation.incrementalSnapshot.dirty.map(\.position), expectedOrder)
    }
}
