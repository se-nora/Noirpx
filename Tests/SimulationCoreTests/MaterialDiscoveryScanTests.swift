/// `MaterialDiscoveryScan` discovers what the loop it replaced discovers, reads
/// every cell of a chunk, and a scan that finds nothing new does not allocate.
/// The heap counts use SimBenchmark's allocation meter.

import WorldTestSupport
import XCTest
@testable import GamePresentation
@testable import SimBenchmark
@testable import SimulationCore

final class MaterialDiscoveryScanTests: XCTestCase {

    /// The discovered sets the shipped scan and the previous loop would have
    /// built from the same snapshots.
    private struct Discovery {
        var shipped = Set<Material>()
        var previous = Set<Material>()

        mutating func scan(_ snapshot: SimulationSnapshot, focus: CellPosition?,
                           file: StaticString = #filePath, line: UInt = #line) {
            previous.formUnion(PreviousDiscoveryScan.found(in: snapshot, streamedFocus: focus,
                                                           discovered: previous))
            shipped.formUnion(MaterialDiscoveryScan.newMaterials(in: snapshot, streamedFocus: focus,
                                                                 discovered: shipped))
            XCTAssertEqual(shipped, previous, "tick \(snapshot.tick)", file: file, line: line)
        }

        /// Steps `scene` and scans an uneven share of its snapshots, as a host
        /// that draws fewer frames than the run ticks.
        mutating func play(_ scene: inout some DiscoveryScanScene, ticks: Int,
                           file: StaticString = #filePath, line: UInt = #line) throws {
            for tick in 0..<ticks {
                try scene.step()
                if tick % 5 != 2 && tick % 7 != 3 {
                    scan(scene.snapshot, focus: scene.streamedFocus, file: file, line: line)
                }
            }
        }
    }

    func testCaveSessionDiscoversWhatThePreviousLoopDid() throws {
        var discovery = Discovery()
        var scene = try DiscoveryCaveScene(seed: DailyWorld.seed)
        try discovery.play(&scene, ticks: 30)

        // A material the run does not hold yet appears far off screen.
        let painted = try XCTUnwrap([Material.sanctuaryWall, .gold, .magicLiquid, .slime, .gunpowder]
            .first { !discovery.shipped.contains($0) })
        let center = scene.run.character.cameraCenter
        let far = CellPosition(x: center.x < 512 ? 1000 : 24, y: 256)
        try scene.run.paint(painted, at: far)
        try scene.step()
        discovery.scan(scene.snapshot, focus: nil)
        XCTAssertTrue(discovery.shipped.contains(painted))

        // A new run keeps what the session discovered.
        var restarted = try DiscoveryCaveScene(seed: DailyWorld.seeds[1])
        try discovery.play(&restarted, ticks: 20)
        XCTAssertTrue(discovery.shipped.contains(painted))
    }

    func testStreamedSessionDiscoversWhatThePreviousLoopDid() throws {
        var discovery = Discovery()
        var scene = try DiscoveryStreamedScene(seed: DailyWorld.seed)
        let start = scene.focus
        try discovery.play(&scene, ticks: 240)
        XCTAssertGreaterThanOrEqual(abs(scene.focus.x - start.x), StreamedRun.viewEdgeCells, "the view moves")
        XCTAssertFalse(discovery.shipped.isEmpty)

        var restarted = try DiscoveryStreamedScene(seed: DailyWorld.seeds[1])
        try discovery.play(&restarted, ticks: 60)
    }

    func testUnchangedChunkIsDiscoveredOnceItEntersTheStreamedView() {
        let focus = CellPosition(x: 32, y: 32)
        let firstOutside = StreamedRunCamera.visibleChunks(focus: focus).x.upperBound + 1
        let snapshot = Self.snapshot([
            ChunkPosition(x: 0, y: 0): .sand,
            ChunkPosition(x: firstOutside - 1, y: 0): .water,
            ChunkPosition(x: firstOutside, y: 0): .gold,
        ])
        var discovery = Discovery()

        discovery.scan(snapshot, focus: focus)
        XCTAssertEqual(discovery.shipped, [.sand, .water])

        discovery.scan(snapshot, focus: CellPosition(x: focus.x + SimulationGrid.chunkSize, y: focus.y))
        XCTAssertEqual(discovery.shipped, [.sand, .water, .gold])
    }

    func testCaveScanCountsEveryLiveChunkHoweverFar() {
        var discovery = Discovery()
        discovery.scan(Self.snapshot([ChunkPosition(x: 0, y: 0): .sand]), focus: nil)
        discovery.scan(Self.snapshot([ChunkPosition(x: 0, y: 0): .sand, ChunkPosition(x: 15, y: 7): .lava]),
                       focus: nil)
        XCTAssertEqual(discovery.shipped, [.sand, .lava])
    }

    func testMaterialIsFoundWhereverItsCellIsInTheChunk() {
        let last = SimulationGrid.chunkSize * SimulationGrid.chunkSize - 1
        let indices = Array(0...8) + Array((last - 8)...last)
        for material in MaterialBrush.drawable {
            for index in indices {
                var cells = [Material](repeating: .empty, count: last + 1)
                cells[index] = material
                XCTAssertEqual(Self.found(in: cells), [material], "\(material) at \(index)")
            }
        }
    }

    func testEveryMaterialOfAMixedChunkIsFound() {
        let cellCount = SimulationGrid.chunkSize * SimulationGrid.chunkSize
        let mixed = (0..<cellCount).map { MaterialBrush.drawable[$0 % MaterialBrush.drawable.count] }
        XCTAssertEqual(Self.found(in: mixed), MaterialBrush.drawable)

        // Runs of eight cells that repeat, and return after another material.
        let runs: [Material] = [.sand, .sand, .water, .sand]
        let striped = (0..<cellCount).map { runs[$0 / 8 % runs.count] }
        XCTAssertEqual(Self.found(in: striped), MaterialBrush.drawable.filter(runs.contains))
    }

    func testEveryMaterialFitsTheScanMask() {
        for material in Material.allCases {
            XCTAssertLessThan(material.rawValue, 32, "\(material)")
        }
    }

    func testScanThatFindsNothingNewDoesNotAllocate() throws {
        var cave = try DiscoveryCaveScene(seed: DailyWorld.seed)
        var streamed = try DiscoveryStreamedScene(seed: DailyWorld.seed)
        try cave.step()
        try streamed.step()
        let meter = try AllocationMeter()
        defer { meter.remove() }

        try assertNoAllocation(&cave, meter: meter, name: "cave")
        try assertNoAllocation(&streamed, meter: meter, name: "streamed")
        try meter.verifyCalibration()
    }

    /// Counts a scan of one snapshot and a scan of the next tick, neither of
    /// which finds anything new.
    private func assertNoAllocation(_ scene: inout some DiscoveryScanScene, meter: AllocationMeter,
                                    name: String) throws {
        let first = scene.snapshot
        let focus = scene.streamedFocus
        try scene.step()
        let next = scene.snapshot
        let nextFocus = scene.streamedFocus
        var discovered = Set(MaterialDiscoveryScan.newMaterials(in: first, streamedFocus: focus, discovered: []))
        discovered.formUnion(MaterialDiscoveryScan.newMaterials(in: next, streamedFocus: nextFocus,
                                                                discovered: discovered))
        XCTAssertFalse(discovered.isSuperset(of: MaterialBrush.drawable), "\(name) has something to look for")

        for (scan, snapshot, focus) in [("first", first, focus), ("next", next, nextFocus)] {
            var found: [Material] = [.sand]
            let counted = try meter.count {
                found = MaterialDiscoveryScan.newMaterials(in: snapshot, streamedFocus: focus,
                                                           discovered: discovered)
            }

            XCTAssertEqual(found, [], "\(name) \(scan)")
            XCTAssertEqual(counted.callingThread, 0, "\(name) \(scan)")
        }
    }

    /// What a cave scan finds in one chunk of `cells`.
    private static func found(in cells: [Material]) -> [Material] {
        let snapshot = snapshot(of: [ChunkSnapshot(position: ChunkPosition(x: 0, y: 0), cells: cells)])
        return MaterialDiscoveryScan.newMaterials(in: snapshot, streamedFocus: nil, discovered: [])
    }

    /// A snapshot holding one cell of each chunk's material, the rest empty.
    private static func snapshot(_ materials: [ChunkPosition: Material]) -> SimulationSnapshot {
        snapshot(of: materials.map { position, material in
            var cells = [Material](repeating: .empty, count: SimulationGrid.chunkSize * SimulationGrid.chunkSize)
            cells[cells.count - 1] = material
            return ChunkSnapshot(position: position, cells: cells)
        })
    }

    private static func snapshot(of chunks: [ChunkSnapshot]) -> SimulationSnapshot {
        SimulationSnapshot(tick: 0, seed: 0, randomState: 0, chunks: chunks,
                           blastFlash: BlastFlash(cells: [], tick: 0),
                           projectiles: [], debris: [], rigidBodies: [])
    }
}
