/// `SimBenchmark --discovery-scan`: runs the host's material discovery scan
/// (`MaterialDiscoveryScan`) and the loop it replaced (`PreviousDiscoveryScan`)
/// alternately on the same snapshots of a walking 1024 x 512 cave run and a
/// streamed world whose camera moves across a gallery, both with the discovered
/// set the host would hold at that tick. It prints each scan's median and p95
/// time and heap allocations, timed without the allocation hook and counted in
/// a second pass over the same ticks.
///
/// Wall-clock timing and load average are harness-only measurements of the
/// local Mac; the simulation core reads no clock.

import Foundation
import GamePresentation
import SimulationCore

/// A scripted run that the discovery benchmark and tests step and scan.
protocol DiscoveryScanScene {
    var snapshot: SimulationSnapshot { get }
    /// What `MaterialDiscoveryScan` takes as `streamedFocus` for this run.
    var streamedFocus: CellPosition? { get }
    mutating func step() throws
}

/// A cave run of the host's 1024 x 512 world, walking back and forth.
struct DiscoveryCaveScene: DiscoveryScanScene {
    var run: CaveRun
    private var tick = 0

    init(seed: UInt64) throws {
        run = try CaveRun(seed: seed)
    }

    var snapshot: SimulationSnapshot { run.simulation.snapshot }

    var streamedFocus: CellPosition? { nil }

    mutating func step() throws {
        try run.advance(horizontal: (tick / 90).isMultiple(of: 2) ? 1 : -1, jump: tick.isMultiple(of: 45))
        tick += 1
    }
}

/// A streamed world under the camera residency whose focus moves along a row
/// from the first gallery toward the far side of the world, so chunks keep
/// entering the view whatever the terrain.
struct DiscoveryStreamedScene: DiscoveryScanScene {
    static let cellsPerTick = 4

    private var world: StreamedWorld
    private var camera = StreamedRunCamera()
    private(set) var focus: CellPosition
    private let direction: Int

    init(seed: UInt64) throws {
        world = try StreamedWorld(seed: seed, pregeneration: false)
        let start = try StreamedRun.startPosition(.gallery(band: 0), generator: world.generator)
        focus = StreamedRun.focus(forCameraCenter: FixtureCharacter(position: start).cameraCenter)
        direction = focus.x < (StreamedWorld.worldCells.minX + StreamedWorld.worldCells.maxX) / 2 ? 1 : -1
        let residency = camera.residency(focus: focus)
        _ = try world.recenter(on: focus, visible: residency.visible, priorities: residency.priorities)
    }

    var snapshot: SimulationSnapshot { world.snapshot }

    var streamedFocus: CellPosition? { focus }

    mutating func step() throws {
        focus = StreamedRun.focus(
            forCameraCenter: CellPosition(x: focus.x + direction * Self.cellsPerTick, y: focus.y)
        )
        let residency = camera.residency(focus: focus)
        _ = try world.advance(focus: focus, visible: residency.visible, priorities: residency.priorities)
    }
}

enum DiscoveryScanBenchmarkError: Error, CustomStringConvertible {
    case resultsDiffer(scene: String, scan: Int)
    case everyMaterialFound(scene: String)

    var description: String {
        switch self {
        case .resultsDiffer(let scene, let scan):
            return "\(scene): scan \(scan) found other materials than the previous loop"
        case .everyMaterialFound(let scene):
            return "\(scene): every drawable material was found, so the scans stopped early"
        }
    }
}

enum DiscoveryScanBenchmark {
    static let measuredScans = 600

    struct Result {
        let scene: String
        /// Chunks the last scan counted: live ones, or the view's.
        var countedChunks = 0
        var discovered = 0
        var previousNanoseconds = (p50: UInt64(0), p95: UInt64(0))
        var newNanoseconds = (p50: UInt64(0), p95: UInt64(0))
        var previousAllocations = (p50: UInt64(0), p95: UInt64(0))
        var newAllocations = (p50: UInt64(0), p95: UInt64(0))

        var line: String {
            let ratio = Double(newNanoseconds.p50) / Double(max(previousNanoseconds.p50, 1))
            return "DISCOVERY_SCAN SCENE=\(scene) SCANS=\(DiscoveryScanBenchmark.measuredScans) "
                + "CHUNKS=\(countedChunks) DISCOVERED=\(discovered)/\(MaterialBrush.drawable.count) "
                + "PREVIOUS_P50_US=\(microseconds(previousNanoseconds.p50)) "
                + "PREVIOUS_P95_US=\(microseconds(previousNanoseconds.p95)) "
                + "NEW_P50_US=\(microseconds(newNanoseconds.p50)) "
                + "NEW_P95_US=\(microseconds(newNanoseconds.p95)) "
                + "RATIO_P50=\(String(format: "%.3f", ratio)) "
                + "PREVIOUS_ALLOCATIONS_P50=\(previousAllocations.p50) "
                + "PREVIOUS_ALLOCATIONS_P95=\(previousAllocations.p95) "
                + "NEW_ALLOCATIONS_P50=\(newAllocations.p50) "
                + "NEW_ALLOCATIONS_P95=\(newAllocations.p95)"
        }

        private func microseconds(_ nanoseconds: UInt64) -> String {
            String(format: "%.1f", Double(nanoseconds) / 1_000)
        }
    }

    /// Both scenes' results: every timed pass runs before the meter is installed.
    static func run() throws -> [Result] {
        let seed = StreamingBenchmark.seed
        var cave = try timed("cave") { try DiscoveryCaveScene(seed: seed) }
        var streamed = try timed("streamed") { try DiscoveryStreamedScene(seed: seed) }

        let meter = try AllocationMeter()
        defer { meter.remove() }
        try count(into: &cave, meter: meter) { try DiscoveryCaveScene(seed: seed) }
        try count(into: &streamed, meter: meter) { try DiscoveryStreamedScene(seed: seed) }
        try meter.verifyCalibration()
        return [cave, streamed]
    }

    private static func timed(_ name: String, makeScene: () throws -> some DiscoveryScanScene) throws -> Result {
        var scene = try makeScene()
        var discovered = Set<Material>()
        var previousSamples: [UInt64] = []
        var newSamples: [UInt64] = []
        var countedChunks = 0
        for scan in 0..<measuredScans {
            try scene.step()
            let snapshot = scene.snapshot
            let focus = scene.streamedFocus
            var previous = Set<Material>()
            var new: [Material] = []
            // The scans swap places each tick, so neither always reads cold cells.
            for runsPrevious in scan.isMultiple(of: 2) ? [true, false] : [false, true] {
                let start = DispatchTime.now().uptimeNanoseconds
                if runsPrevious {
                    previous = PreviousDiscoveryScan.found(in: snapshot, streamedFocus: focus,
                                                           discovered: discovered)
                    previousSamples.append(DispatchTime.now().uptimeNanoseconds - start)
                } else {
                    new = MaterialDiscoveryScan.newMaterials(in: snapshot, streamedFocus: focus,
                                                             discovered: discovered)
                    newSamples.append(DispatchTime.now().uptimeNanoseconds - start)
                }
            }
            guard previous.subtracting(discovered) == Set(new) else {
                throw DiscoveryScanBenchmarkError.resultsDiffer(scene: name, scan: scan)
            }
            discovered.formUnion(new)
            countedChunks = counted(snapshot, focus: focus)
        }
        guard !discovered.isSuperset(of: MaterialBrush.drawable) else {
            throw DiscoveryScanBenchmarkError.everyMaterialFound(scene: name)
        }
        let previousTimes = Metrics.percentiles(previousSamples)
        let newTimes = Metrics.percentiles(newSamples)
        var result = Result(scene: name)
        result.countedChunks = countedChunks
        result.discovered = discovered.count
        result.previousNanoseconds = (previousTimes.p50, previousTimes.p95)
        result.newNanoseconds = (newTimes.p50, newTimes.p95)
        return result
    }

    private static func count(into result: inout Result, meter: AllocationMeter,
                              makeScene: () throws -> some DiscoveryScanScene) throws {
        var scene = try makeScene()
        var discovered = Set<Material>()
        var previousSamples: [UInt64] = []
        var newSamples: [UInt64] = []
        for _ in 0..<measuredScans {
            try scene.step()
            let snapshot = scene.snapshot
            let focus = scene.streamedFocus
            var new: [Material] = []
            previousSamples.append(try meter.count {
                _ = PreviousDiscoveryScan.found(in: snapshot, streamedFocus: focus, discovered: discovered)
            }.callingThread)
            newSamples.append(try meter.count {
                new = MaterialDiscoveryScan.newMaterials(in: snapshot, streamedFocus: focus,
                                                         discovered: discovered)
            }.callingThread)
            discovered.formUnion(new)
        }
        let previous = Metrics.percentiles(previousSamples)
        let new = Metrics.percentiles(newSamples)
        result.previousAllocations = (previous.p50, previous.p95)
        result.newAllocations = (new.p50, new.p95)
    }

    /// The live chunks of `snapshot` that a scan with `focus` counts.
    private static func counted(_ snapshot: SimulationSnapshot, focus: CellPosition?) -> Int {
        guard let focus else { return snapshot.chunks.fullKeys.count }
        let region = StreamedRunCamera.visibleChunks(focus: focus)
        return snapshot.chunks.fullKeys.count(where: region.contains)
    }
}

func runDiscoveryScanMode() throws {
    for result in try DiscoveryScanBenchmark.run() {
        print(result.line)
    }
    var loads = [Double](repeating: 0, count: 3)
    let load = getloadavg(&loads, 3) == 3 ? loads.map { String(format: "%.2f", $0) }.joined(separator: ",") : "unknown"
    print("DISCOVERY_SCAN VIEW_CELLS=\(StreamedRun.viewEdgeCells) LOAD_1M_5M_15M=\(load) "
        + "CORES=\(ProcessInfo.processInfo.activeProcessorCount)")
}
