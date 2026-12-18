import GamePresentation
import XCTest
@testable import SimulationCore

/// Literal digests of fixed scenarios, captured at commit bbb49d84, before any
/// chunk array buffer was recycled. A difference means published or simulated
/// bytes changed; never record these values again to make a change pass. The
/// one re-record so far was the digest layout change of version 21, which
/// appended the liquid flow field to every digest.
///
/// Every scenario holds the last two published snapshots, as the app does, so a
/// buffer reused while still referenced shows up in a digest.
final class SnapshotDigestPinTests: XCTestCase {
    private static let seed: UInt64 = 42
    private static let tickCount: UInt64 = 300
    private static let pinInterval: UInt64 = 50

    private static let caveScanPins: [UInt64] = [
        16785531387011803528, 3622330193859565013, 12104168439912777508,
        8500615483286413454, 10083013935657241564, 703914110478906566,
    ]
    private static let cavePhasedPins: [UInt64] = [
        11937915512808083156, 14681890493844105841, 13352866538159187881,
        16199552247666912775, 1614352335625294647, 9842957547855838351,
    ]
    private static let streamedPins: [UInt64] = [
        16165267331830945792, 3091772566723442693, 3972680653750216069,
        1825483909121420018, 10507442168170001460, 1926476917709687649,
    ]

    func testCaveBasinPourKeepsPinnedDigestsOnTheScanSchedule() throws {
        XCTAssertEqual(try caveDigests(schedule: .scan), Self.caveScanPins)
    }

    func testCaveBasinPourKeepsPinnedDigestsOnFourPhasedWorkers() throws {
        XCTAssertEqual(try caveDigests(schedule: .phased(workers: 4)), Self.cavePhasedPins)
    }

    func testStreamedBasinPourKeepsPinnedDigestsAcrossEvictionAndReinstall() throws {
        XCTAssertEqual(try streamedDigests(), Self.streamedPins)
    }

    // MARK: Scenarios

    /// A walled basin with water, sand and fire poured into it.
    private struct Basin {
        static let width = 40
        static let height = 30

        let originX: Int
        let originY: Int

        init(chunk: ChunkPosition) {
            originX = chunk.x * Simulation.chunkWidth + 12
            originY = chunk.y * Simulation.chunkWidth + 17
        }

        /// The radius-1 strokes that build the basin, one batch per tick:
        /// clear the inside, then floor and lid, then both walls.
        var strokeBatches: [[(from: CellPosition, to: CellPosition, material: Material)]] {
            let left = originX + 1
            let right = originX + Self.width - 2
            let bottom = originY + 1
            let top = originY + Self.height - 2
            func row(_ y: Int, _ material: Material) -> (from: CellPosition, to: CellPosition, material: Material) {
                (CellPosition(x: left, y: y), CellPosition(x: right, y: y), material)
            }
            func column(_ x: Int) -> (from: CellPosition, to: CellPosition, material: Material) {
                (CellPosition(x: x, y: bottom), CellPosition(x: x, y: top), .solid)
            }
            return [
                stride(from: bottom, through: top, by: 3).map { row($0, .empty) },
                [row(bottom, .solid), row(top, .solid)],
                [column(left), column(right)],
            ]
        }

        func holdsWater(_ snapshot: SimulationSnapshot) throws -> Bool {
            try (originY..<originY + Self.height).contains { y in
                try (originX..<originX + Self.width).contains { x in
                    try snapshot.material(at: CellPosition(x: x, y: y)) == .water
                }
            }
        }

        /// The cells painted on `tick`, all near the top of the basin.
        func pours(tick: UInt64) -> [(position: CellPosition, material: Material)] {
            let y = originY + Self.height - 3
            var cells: [(position: CellPosition, material: Material)] = [
                (CellPosition(x: originX + 20, y: y), .water)
            ]
            if tick % 3 == 0 { cells.append((CellPosition(x: originX + 9, y: y), .sand)) }
            if tick % 7 == 0 { cells.append((CellPosition(x: originX + 31, y: y), .fire)) }
            return cells
        }
    }

    private func caveDigests(schedule: SimulationSchedule) throws -> [UInt64] {
        var run = try CaveRun(seed: Self.seed, width: 256, height: 128, schedule: schedule)
        let basin = Basin(chunk: ChunkPosition(x: 2, y: 0))
        let batches = basin.strokeBatches
        var held: [SimulationSnapshot] = []
        var digests: [UInt64] = []
        for tick in 1...Self.tickCount {
            if tick <= UInt64(batches.count) {
                for stroke in batches[Int(tick) - 1] {
                    try run.enqueuePaintStroke(from: stroke.from, to: stroke.to, radius: 1,
                                               material: stroke.material)
                }
            } else {
                for pour in basin.pours(tick: tick) {
                    try run.paint(pour.material, at: pour.position)
                }
            }
            try run.advance(horizontal: 0, jump: false)
            held = Array((held + [run.simulation.snapshot]).suffix(2))
            if tick % Self.pinInterval == 0 { digests.append(try XCTUnwrap(held.last).digest) }
        }
        XCTAssertEqual(run.outcome, .playing, "the run ended early")
        XCTAssertTrue(try basin.holdsWater(XCTUnwrap(held.last)), "nothing was poured into the basin")
        return digests
    }

    /// The focus rests, moves far enough right to evict the basin's chunk,
    /// returns, and rests again.
    private func streamedDigests() throws -> [UInt64] {
        var world = try StreamedWorld(seed: Self.seed, workers: 4)
        let spawn = try StreamedRun.startPosition(.spawnPad, generator: StreamedWorldGenerator(seed: Self.seed))
        var focus = StreamedRun.focus(forCameraCenter: spawn)
        let home = ChunkPosition(cell: focus)
        let basin = Basin(chunk: ChunkPosition(x: home.x + 1, y: home.y))
        let basinChunk = ChunkPosition(x: home.x + 1, y: home.y)
        let batches = basin.strokeBatches

        var camera = StreamedRunCamera()
        let start = camera.residency(focus: focus)
        _ = try world.recenter(on: focus, visible: start.visible, priorities: start.priorities)

        var held: [SimulationSnapshot] = []
        var digests: [UInt64] = []
        for tick in 1...Self.tickCount {
            if (61...160).contains(tick) {
                focus = CellPosition(x: focus.x + StreamedWorld.maxFocusStepPerTick, y: focus.y)
            } else if (161...260).contains(tick) {
                focus = CellPosition(x: focus.x - StreamedWorld.maxFocusStepPerTick, y: focus.y)
            }
            if tick <= UInt64(batches.count) {
                for stroke in batches[Int(tick) - 1] {
                    try world.enqueuePaintStroke(from: stroke.from, to: stroke.to, radius: 1,
                                                 material: stroke.material, tick: tick)
                }
            } else if world.isResident(basinChunk) {
                for pour in basin.pours(tick: tick) {
                    try world.enqueue(SimulationCommand(tick: tick, position: pour.position,
                                                        material: pour.material))
                }
            }
            let residency = camera.residency(focus: focus)
            _ = try world.advance(focus: focus, visible: residency.visible, priorities: residency.priorities)
            held = Array((held + [world.snapshot]).suffix(2))
            if tick % Self.pinInterval == 0 { digests.append(try XCTUnwrap(held.last).digest) }
            if tick == 150 { XCTAssertFalse(world.isResident(basinChunk), "the basin chunk was not evicted") }
        }
        XCTAssertTrue(world.isResident(basinChunk), "the basin chunk was not reinstalled")
        XCTAssertEqual(world.currentTick, Self.tickCount)
        XCTAssertTrue(try basin.holdsWater(XCTUnwrap(held.last)), "nothing was poured into the basin")
        return digests
    }
}
