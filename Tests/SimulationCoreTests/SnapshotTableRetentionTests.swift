import Foundation
import XCTest
@testable import SimBenchmark
@testable import SimulationCore

/// The snapshots the reader thread of
/// `testReaderThreadDigestsHeldSnapshotsDuringAppRetention` digests, and what it
/// saw, behind a lock.
private final class RetainedSnapshotReader: @unchecked Sendable {
    private let lock = NSLock()
    private var stopRequested = false
    private var published: [(snapshot: SimulationSnapshot, digest: UInt64)] = []
    private var readCount = 0
    private var mismatchCount = 0

    var shouldStop: Bool { lock.withLock { stopRequested } }
    func stop() { lock.withLock { stopRequested = true } }
    func publish(_ held: [(snapshot: SimulationSnapshot, digest: UInt64)]) { lock.withLock { published = held } }
    var held: [(snapshot: SimulationSnapshot, digest: UInt64)] { lock.withLock { published } }
    func record(matches: Bool) {
        lock.withLock {
            readCount += 1
            if !matches { mismatchCount += 1 }
        }
    }
    var reads: Int { lock.withLock { readCount } }
    var mismatches: Int { lock.withLock { mismatchCount } }
}

/// `Simulation.snapshot` writes only a chunk table no snapshot references. An
/// unheld table is updated in place, a held clean one is published again, and
/// while the last two snapshots are held the build writes the spare their
/// predecessor released; only when every table is held does it copy once.
/// Published snapshots never change, and every build equals an uncopied twin.
final class SnapshotTableRetentionTests: XCTestCase {
    /// Chunk-table storage of the 64-chunk world is several kilobytes; every
    /// other allocation of a build is far smaller.
    private static let tableStorageSize: UInt = 4_096

    /// The 8x8 chunk grid of `anchoredWorld`.
    private static let gridChunks: [ChunkPosition] = (-4...3).flatMap { y in
        (-4...3).map { x in ChunkPosition(x: x, y: y) }
    }

    /// Chunk (0, 0)'s cell that `step` toggles every tick.
    private static let toggleCell = CellPosition(x: 30, y: 50)

    /// The anchor cell inside `chunk`.
    private func anchor(in chunk: ChunkPosition) -> CellPosition {
        CellPosition(x: chunk.x * SimulationGrid.chunkSize + 5, y: chunk.y * SimulationGrid.chunkSize + 5)
    }

    /// 64 chunks, one solid anchor each, placed on tick 1.
    private func anchoredWorld(seed: UInt64) throws -> Simulation {
        var simulation = Simulation(seed: seed)
        for chunk in Self.gridChunks {
            try simulation.enqueue(SimulationCommand(tick: 1, position: anchor(in: chunk), material: .solid))
        }
        return simulation
    }

    /// Advances one tick that writes chunk (0, 0): solid on even ticks, empty
    /// on odd ones.
    private func step(_ simulation: inout Simulation) throws {
        let tick = simulation.currentTick &+ 1
        try simulation.enqueue(SimulationCommand(tick: tick, position: Self.toggleCell,
                                                 material: tick % 2 == 0 ? .solid : .empty))
        try simulation.advance()
    }

    /// What one dropped build published.
    private struct Built {
        let table: ObjectIdentifier
        let digest: UInt64
        let entryCount: Int
        let keys: Set<ChunkPosition>
        let toggled: Material
    }

    /// Builds a snapshot and drops it before returning, keeping no reference
    /// to its table.
    private func build(_ simulation: Simulation) throws -> Built {
        let snapshot = simulation.snapshot
        return Built(table: ObjectIdentifier(snapshot.chunks.table), digest: snapshot.digest,
                     entryCount: snapshot.chunks.all.count, keys: snapshot.chunks.fullKeys,
                     toggled: try snapshot.material(at: Self.toggleCell))
    }

    /// The table identity of a snapshot built and dropped inside this call.
    private func builtTable(of simulation: Simulation) -> ObjectIdentifier {
        ObjectIdentifier(simulation.snapshot.chunks.table)
    }

    private func ringIdentities(of simulation: Simulation) -> Set<ObjectIdentifier> {
        let ring = simulation.snapshotTableIdentitiesForTesting
        return Set([ring.current] + ring.spares)
    }

    // MARK: - Table choice

    func testUnheldBuildsUpdateTheCurrentTableInPlace() throws {
        var simulation = try anchoredWorld(seed: 31)
        var twin = try anchoredWorld(seed: 31)
        try simulation.advance()
        try twin.advance()
        let first = try build(simulation)
        XCTAssertEqual(first.entryCount, 64)
        XCTAssertEqual(first.digest, twin.snapshot.digest)
        var toggled: [Material] = []
        for _ in 0..<5 {
            try step(&simulation)
            try step(&twin)
            let built = try build(simulation)
            toggled.append(built.toggled)
            XCTAssertEqual(built.table, first.table)
            XCTAssertEqual(built.digest, twin.snapshot.digest)
            let ring = simulation.snapshotTableIdentitiesForTesting
            XCTAssertEqual(ring.current, first.table)
            XCTAssertEqual(ring.spares, [])
        }
        XCTAssertEqual(toggled, [.solid, .empty, .solid, .empty, .solid], "every tick must change chunk (0, 0)")
    }

    func testHeldCleanBuildRepublishesTheHeldTable() throws {
        var simulation = try anchoredWorld(seed: 32)
        try simulation.advance()
        try step(&simulation)
        let held = simulation.snapshot
        withExtendedLifetime(held) {
            XCTAssertEqual(builtTable(of: simulation), ObjectIdentifier(held.chunks.table))
            XCTAssertEqual(simulation.snapshotTableIdentitiesForTesting.spares, [])
        }
    }

    func testAppRetentionCyclesThreeTables() throws {
        var simulation = try anchoredWorld(seed: 33)
        try simulation.advance()
        var retained: [(snapshot: SimulationSnapshot, digest: UInt64)] = []
        var builtFromTickFour: Set<ObjectIdentifier> = []
        var releasedCount = 0
        for _ in 0..<60 {
            try step(&simulation)
            let snapshot = simulation.snapshot
            retained.append((snapshot, snapshot.digest))
            if simulation.currentTick >= 4 {
                builtFromTickFour.insert(ObjectIdentifier(snapshot.chunks.table))
                XCTAssertEqual(ringIdentities(of: simulation).count, 3, "tick \(simulation.currentTick)")
            }
            if retained.count > 2 {
                let released = retained.removeFirst()
                XCTAssertEqual(released.snapshot.digest, released.digest, "tick \(released.snapshot.tick)")
                releasedCount += 1
            }
        }
        XCTAssertEqual(builtFromTickFour.count, 3)
        XCTAssertEqual(releasedCount, 58)
        for entry in retained {
            XCTAssertEqual(entry.snapshot.digest, entry.digest)
        }
    }

    func testFreeSparesAreEmptiedAtAdvanceStart() throws {
        var simulation = try anchoredWorld(seed: 34)
        try simulation.advance()
        var retained: [SimulationSnapshot] = []
        for _ in 0..<10 {
            try step(&simulation)
            retained.append(simulation.snapshot)
            if retained.count > 2 { retained.removeFirst() }
        }
        let heldTables = Set(retained.map { ObjectIdentifier($0.chunks.table) })
        let before = simulation.snapshotTableIdentitiesForTesting
        let freeBefore = zip(before.spares, before.spareEntryCounts).filter { !heldTables.contains($0.0) }
        XCTAssertEqual(freeBefore.map { $0.1 }, [64], "the released table still holds its entries")

        try step(&simulation)

        let ring = simulation.snapshotTableIdentitiesForTesting
        XCTAssertEqual(ring.current, ObjectIdentifier(retained[1].chunks.table))
        XCTAssertEqual(ring.spares, before.spares)
        var freeCount = 0
        for (identity, count) in zip(ring.spares, ring.spareEntryCounts) {
            if heldTables.contains(identity) {
                XCTAssertEqual(count, 64, "a held spare keeps its entries")
            } else {
                XCTAssertEqual(count, 0, "a free spare is emptied")
                freeCount += 1
            }
        }
        XCTAssertEqual(freeCount, 1)
        XCTAssertEqual(retained[1].chunks.all.count, 64)
        XCTAssertEqual(retained[0].chunks.all.count, 64)
        withExtendedLifetime(retained) {}
    }

    func testHoldingOnlyTheLastSnapshotAlternatesTwoTables() throws {
        var simulation = try anchoredWorld(seed: 41)
        var twin = try anchoredWorld(seed: 41)
        try simulation.advance()
        try twin.advance()
        var last = simulation.snapshot
        var tables = [ObjectIdentifier(last.chunks.table)]
        for _ in 0..<8 {
            try step(&simulation)
            try step(&twin)
            let digest = last.digest
            let next = simulation.snapshot
            XCTAssertEqual(last.digest, digest)
            XCTAssertEqual(next.digest, twin.snapshot.digest)
            tables.append(ObjectIdentifier(next.chunks.table))
            last = next
        }
        XCTAssertEqual(Set(tables).count, 2, "the free newer spare is written again")
        for index in 1..<tables.count {
            XCTAssertNotEqual(tables[index], tables[index - 1], "build \(index)")
        }
        XCTAssertEqual(simulation.snapshotTableIdentitiesForTesting.spares.count, 1)
    }

    // MARK: - Live-set changes on held tables

    /// A spare released after `advance` still holds its entries. Writing it
    /// after the live set moved, at an unchanged chunk count, must drop the
    /// key of the chunk that is gone. The extra chunk cycles four stops while
    /// the tables cycle three, so from move 4 on each build writes a released
    /// table whose extra key is no longer live.
    func testSpareReleasedAfterAdvanceDropsStaleKeysAfterALiveSetChange() throws {
        let stops = [ChunkPosition(x: 5, y: 5), ChunkPosition(x: -6, y: 6),
                     ChunkPosition(x: 7, y: -7), ChunkPosition(x: -8, y: -8)]
        var simulation = try anchoredWorld(seed: 42)
        var twin = try anchoredWorld(seed: 42)
        try simulation.advance()
        try twin.advance()
        simulation.set(.solid, at: anchor(in: stops[0]))
        twin.set(.solid, at: anchor(in: stops[0]))
        var retained: [(snapshot: SimulationSnapshot, digest: UInt64)] = []
        var reusedSpares = 0
        for move in 1...12 {
            try step(&simulation)
            try step(&twin)
            // Released after the advance, so its table is not emptied. Only
            // the table's identity and keys outlive this block.
            var released: (table: ObjectIdentifier, keys: Set<ChunkPosition>)?
            if retained.count > 2 {
                let oldest = retained.removeFirst()
                XCTAssertEqual(oldest.snapshot.digest, oldest.digest, "move \(move)")
                released = (ObjectIdentifier(oldest.snapshot.chunks.table), Set(oldest.snapshot.chunks.all.keys))
            }
            let from = stops[(move - 1) % stops.count]
            let to = stops[move % stops.count]
            for position in [from, to] {
                let material: Material = position == to ? .solid : .empty
                simulation.set(material, at: anchor(in: position))
                twin.set(material, at: anchor(in: position))
            }
            if let released {
                let ring = simulation.snapshotTableIdentitiesForTesting
                let spare = try XCTUnwrap(ring.spares.firstIndex(of: released.table), "move \(move)")
                XCTAssertEqual(ring.spareEntryCounts[spare], 65, "move \(move): the spare was not emptied")
            }
            let snapshot = simulation.snapshot
            if let released {
                XCTAssertEqual(ObjectIdentifier(snapshot.chunks.table), released.table, "move \(move)")
                XCTAssertEqual(released.keys.subtracting(snapshot.chunks.fullKeys),
                               [stops[(move - 3) % stops.count]], "move \(move): the spare held a stale key")
                reusedSpares += 1
            }
            XCTAssertEqual(snapshot.chunks.all.count, 65, "move \(move)")
            XCTAssertEqual(Set(snapshot.chunks.all.keys), snapshot.chunks.fullKeys, "move \(move)")
            XCTAssertTrue(snapshot.chunks.fullKeys.contains(to), "move \(move)")
            XCTAssertFalse(snapshot.chunks.fullKeys.contains(from), "move \(move)")
            XCTAssertEqual(snapshot.digest, twin.snapshot.digest, "move \(move)")
            retained.append((snapshot, snapshot.digest))
        }
        XCTAssertEqual(reusedSpares, 9, "moves 4 to 12 each write the released table")
        for entry in retained {
            XCTAssertEqual(entry.snapshot.digest, entry.digest)
        }
    }

    func testLiveCountChangeWithEveryTableHeldBuildsANewTable() throws {
        var simulation = try anchoredWorld(seed: 43)
        var twin = try anchoredWorld(seed: 43)
        try simulation.advance()
        try twin.advance()
        var held: [SimulationSnapshot] = []
        for _ in 0..<3 {
            try step(&simulation)
            try step(&twin)
            held.append(simulation.snapshot)
        }
        let heldTables = Set(held.map { ObjectIdentifier($0.chunks.table) })
        XCTAssertEqual(heldTables.count, 3)
        XCTAssertEqual(ringIdentities(of: simulation), heldTables)
        let digests = held.map(\.digest)

        let added = ChunkPosition(x: 5, y: 5)
        simulation.set(.solid, at: anchor(in: added))
        twin.set(.solid, at: anchor(in: added))
        let snapshot = simulation.snapshot

        XCTAssertFalse(heldTables.contains(ObjectIdentifier(snapshot.chunks.table)))
        XCTAssertEqual(snapshot.chunks.all.count, 65)
        XCTAssertEqual(snapshot.digest, twin.snapshot.digest)
        XCTAssertEqual(held.map(\.digest), digests)
        XCTAssertEqual(held.map { $0.chunks.all.count }, [64, 64, 64])
        withExtendedLifetime(held) {}
    }

    // MARK: - Allocations

    func testSpareReuseBuildAllocatesNoTable() throws {
        #if DEBUG
        throw XCTSkip("debug builds check the cache against a freshly built set")
        #else
        var simulation = try anchoredWorld(seed: 35)
        try simulation.advance()
        var retained: [SimulationSnapshot] = []
        for _ in 0..<8 {
            try step(&simulation)
            retained.append(simulation.snapshot)
            if retained.count > 2 { retained.removeFirst() }
        }
        let meter = try AllocationMeter(recordedSizeCapacity: 64)
        defer { meter.remove() }
        var built: SimulationSnapshot?
        // Uncounted window: one-time runtime metadata of the test's own code.
        try step(&simulation)
        _ = try meter.count { built = simulation.snapshot }
        retained.append(try XCTUnwrap(built))
        built = nil
        retained.removeFirst()

        let ringBefore = ringIdentities(of: simulation)
        XCTAssertEqual(ringBefore.count, 3)
        try step(&simulation)
        _ = try meter.count { built = simulation.snapshot }
        let sizes = meter.recordedSizes
        XCTAssertFalse(meter.recordedSizesTruncated, "sizes \(sizes)")
        XCTAssertEqual(sizes.filter { $0 >= Self.tableStorageSize }, [], "sizes \(sizes)")
        let snapshot = try XCTUnwrap(built)
        XCTAssertTrue(ringBefore.contains(ObjectIdentifier(snapshot.chunks.table)))
        XCTAssertFalse(retained.contains { $0.chunks.table === snapshot.chunks.table })
        XCTAssertEqual(snapshot.chunks.all.count, 64)
        withExtendedLifetime(retained) {}
        #endif
    }

    func testFallbackWithEveryTableHeldCopiesOnce() throws {
        #if DEBUG
        throw XCTSkip("debug builds check the cache against a freshly built set")
        #else
        var simulation = try anchoredWorld(seed: 36)
        var twin = try anchoredWorld(seed: 36)
        try simulation.advance()
        try twin.advance()
        var held: [SimulationSnapshot] = []
        for _ in 0..<2 {
            try step(&simulation)
            try step(&twin)
            held.append(simulation.snapshot)
        }
        let meter = try AllocationMeter(recordedSizeCapacity: 64)
        defer { meter.remove() }
        var built: SimulationSnapshot?
        // Uncounted window: one-time runtime metadata of the test's own code.
        try step(&simulation)
        try step(&twin)
        _ = try meter.count { built = simulation.snapshot }
        held.append(try XCTUnwrap(built))
        built = nil

        let heldTables = Set(held.map { ObjectIdentifier($0.chunks.table) })
        XCTAssertEqual(heldTables.count, 3)
        XCTAssertEqual(ringIdentities(of: simulation), heldTables)
        let heldDigests = held.map(\.digest)
        let previousCapacity = held[2].chunks.all.capacity

        try step(&simulation)
        try step(&twin)
        _ = try meter.count { built = simulation.snapshot }
        let sizes = meter.recordedSizes
        XCTAssertFalse(meter.recordedSizesTruncated, "sizes \(sizes)")
        XCTAssertEqual(sizes.filter { $0 >= Self.tableStorageSize }.count, 1, "sizes \(sizes)")
        let snapshot = try XCTUnwrap(built)
        XCTAssertFalse(heldTables.contains(ObjectIdentifier(snapshot.chunks.table)))
        XCTAssertEqual(snapshot.chunks.all.capacity, previousCapacity)
        XCTAssertEqual(held.map(\.digest), heldDigests)
        XCTAssertEqual(snapshot.digest, twin.snapshot.digest)
        withExtendedLifetime(held) {}
        #endif
    }

    // MARK: - Readers and copies

    func testReaderThreadDigestsHeldSnapshotsDuringAppRetention() throws {
        var simulation = try anchoredWorld(seed: 37)
        try simulation.advance()
        let reader = RetainedSnapshotReader()
        let finished = DispatchSemaphore(value: 0)
        let thread = Thread {
            repeat {
                for entry in reader.held {
                    reader.record(matches: entry.snapshot.digest == entry.digest)
                }
            } while !reader.shouldStop
            finished.signal()
        }
        thread.start()

        var retained: [(snapshot: SimulationSnapshot, digest: UInt64)] = []
        for _ in 0..<300 {
            try step(&simulation)
            let snapshot = simulation.snapshot
            retained.append((snapshot, snapshot.digest))
            if retained.count > 2 { retained.removeFirst() }
            reader.publish(retained)
        }
        reader.stop()
        finished.wait()

        XCTAssertGreaterThan(reader.reads, 0)
        XCTAssertEqual(reader.mismatches, 0)
        for entry in retained {
            XCTAssertEqual(entry.snapshot.digest, entry.digest)
        }
    }

    // Copies of a `Simulation` share chunk storage and the snapshot cache until
    // one is mutated; the copy tests below make each copy differ by a chunk
    // only it allocates.

    func testCopiesBuildingABAWithEachFirstSnapshotHeld() throws {
        let cellA = anchor(in: ChunkPosition(x: 5, y: 0))
        let cellB = anchor(in: ChunkPosition(x: -6, y: 0))
        var a = try anchoredWorld(seed: 38)
        try a.advance()
        _ = a.snapshot
        var b = a
        var twinA = try anchoredWorld(seed: 38)
        var twinB = try anchoredWorld(seed: 38)
        try twinA.advance()
        try twinB.advance()
        a.set(.solid, at: cellA)
        twinA.set(.solid, at: cellA)
        b.set(.solid, at: cellB)
        twinB.set(.solid, at: cellB)
        try a.advance()
        try twinA.advance()
        try b.advance()
        try twinB.advance()

        let a1 = a.snapshot
        let a1Digest = a1.digest
        let b1 = b.snapshot
        let b1Digest = b1.digest
        XCTAssertFalse(a1.chunks.table === b1.chunks.table)
        XCTAssertEqual(a1Digest, twinA.snapshot.digest)
        XCTAssertEqual(b1Digest, twinB.snapshot.digest)

        a.set(.empty, at: cellA)
        twinA.set(.empty, at: cellA)
        try a.advance()
        try twinA.advance()
        let a2 = a.snapshot

        XCTAssertFalse(a2.chunks.table === a1.chunks.table)
        XCTAssertFalse(a2.chunks.table === b1.chunks.table)
        XCTAssertEqual(a1.digest, a1Digest)
        XCTAssertEqual(b1.digest, b1Digest)
        XCTAssertEqual(a2.digest, twinA.snapshot.digest)
        XCTAssertEqual(b1.digest, twinB.snapshot.digest)
        XCTAssertEqual(try a2.material(at: cellA), .empty)
        XCTAssertEqual(try b1.material(at: cellB), .solid)
        withExtendedLifetime((a1, b1, a2)) {}
    }

    func testCopyMutationAfterACleanMatchLeavesTheSharedTable() throws {
        var a = try anchoredWorld(seed: 39)
        try a.advance()
        let s = a.snapshot
        let s2 = a.snapshot
        XCTAssertTrue(s.chunks.table === s2.chunks.table, "a clean build publishes the held table again")
        let digest = s.digest

        let cellB = anchor(in: ChunkPosition(x: 5, y: 0))
        var b = a
        b.set(.solid, at: cellB)
        try b.advance()
        let built = b.snapshot

        XCTAssertFalse(built.chunks.table === s.chunks.table)
        XCTAssertEqual(try built.material(at: cellB), .solid)
        XCTAssertEqual(try s.material(at: cellB), .empty)
        XCTAssertEqual(s.digest, digest)
        XCTAssertEqual(s2.digest, digest)
        XCTAssertEqual(a.snapshot, s)
        withExtendedLifetime((s, s2, built)) {}
    }

    func testLiveSetChangeOnAnUnheldTableKeepsItsIdentity() throws {
        var simulation = try anchoredWorld(seed: 40)
        var twin = try anchoredWorld(seed: 40)
        try simulation.advance()
        try twin.advance()
        let before = try build(simulation)
        let removed = ChunkPosition(x: 3, y: 3)
        let added = ChunkPosition(x: 5, y: 5)
        XCTAssertTrue(before.keys.contains(removed))
        XCTAssertFalse(before.keys.contains(added))
        func moveChunk(_ world: inout Simulation) {
            world.set(.empty, at: anchor(in: removed))
            world.set(.solid, at: anchor(in: added))
        }
        moveChunk(&simulation)
        moveChunk(&twin)

        let after = try build(simulation)
        XCTAssertEqual(after.table, before.table)
        XCTAssertEqual(simulation.allocatedChunkCount, 64)
        XCTAssertEqual(after.entryCount, simulation.allocatedChunkCount)
        XCTAssertTrue(after.keys.contains(added))
        XCTAssertFalse(after.keys.contains(removed))
        XCTAssertEqual(after.digest, twin.snapshot.digest)
        XCTAssertEqual(simulation.snapshotTableIdentitiesForTesting.spares, [])
    }
}
