/// `SimBenchmark --snapshot-churn`: the guard against per-tick chunk array
/// reallocation while published snapshots are retained.
///
/// Two scenes run the app's way of stepping and publishing, each with a closed
/// solid basin that takes one water cell a tick: a phased cave run, and a
/// streamed run with a stationary character. The cave scene also drains the
/// dirty and removed sets, which the app does not. Each scene runs under two
/// retention models of the published values:
/// - `app`: the newest and the previous publish (`DoubleBuffer`'s front and
///   back) plus the main thread's copy, one tick behind. It is budgeted.
/// - `stress`: the same, plus the main thread's pending tasks. Every publish is
///   queued, the main thread drains the queue only on every second publish,
///   and every 16th tick a pump of two steps passes without a read. It is
///   printed for information, not budgeted: its value follows the modelled lag.
///
/// The counts come from `AllocationMeter`; a scene that stops stepping, ends,
/// stops changing or changes its chunk residency fails the guard instead of
/// reporting numbers.

import Foundation
import GamePresentation
import SimulationCore

/// Why the guard cannot vouch for its numbers; SimBenchmark prints the
/// description and exits 1.
enum SnapshotChurnError: Error, Equatable, CustomStringConvertible {
    case tickNotAdvanced(scene: String, tick: UInt64)
    case runEnded(scene: String, tick: UInt64)
    case residencyChanged(scene: String, tick: UInt64)
    case tooFewDirtyChunks(scene: String, dirtyChunks: Int, ticks: Int)
    case basinNotSimulated(scene: String)
    case pourRefused(scene: String, tick: UInt64)

    var description: String {
        let cause: String
        switch self {
        case .tickNotAdvanced(let scene, let tick):
            cause = "\(scene) did not advance by one tick after tick \(tick)"
        case .runEnded(let scene, let tick):
            cause = "\(scene) stopped playing after tick \(tick)"
        case .residencyChanged(let scene, let tick):
            cause = "\(scene) changed its allocated or resident chunks after tick \(tick)"
        case .tooFewDirtyChunks(let scene, let dirtyChunks, let ticks):
            cause = "\(scene) published \(dirtyChunks) dirty chunks in \(ticks) ticks, fewer than one a tick"
        case .basinNotSimulated(let scene):
            cause = "\(scene) does not simulate the chunk that holds its basin"
        case .pourRefused(let scene, let tick):
            cause = "\(scene) refused the water cell after tick \(tick)"
        }
        return "snapshot churn: \(cause)"
    }
}

enum SnapshotChurnBenchmark {
    static let warmupTicks = 120
    static let countedTicks = 240

    /// Upper bounds on the `retention=app` lines, each at most 10% of the
    /// baseline measured on 2026-12-13 without buffer recycling (allocations
    /// and bytes per dirty chunk: cave 4.087 and 79,653; streamed 20.000 and
    /// 389,760).
    static let allocationsPerDirtyChunkBudget = 0.4
    static let bytesPerDirtyChunkBudget = 7_900.0

    enum SceneKind: String, CaseIterable {
        case cave
        case streamed

        /// Upper bound on `allBytesPerTick` of the `retention=app` line: every
        /// byte one tick allocates on any thread, a ceiling for regressions on
        /// the publish path. The streamed value is 110% (rounded down) of the
        /// largest of three runs of `--snapshot-churn`, 45,875.80 bytes per
        /// tick, which is mostly `Simulation.advance`: the snapshot chunk
        /// tables are updated in place, so the publish path copies no
        /// dictionary. The cave value is 110% (rounded down) of an earlier
        /// measurement, 129,502.13 bytes per tick, and stays above the three
        /// current runs (136,933.60 to 136,978.33): 110% of those would exceed
        /// it, so the cave scene's figure is not lowered. Its bytes are mostly
        /// `Simulation.advance` and the creatures, which this guard does not
        /// attribute.
        var allBytesPerTickBudget: Double {
            switch self {
            case .cave: return 142_452
            case .streamed: return 50_463
            }
        }

        func makeScene() throws -> any ChurnScene {
            switch self {
            case .cave: return try CaveChurnScene()
            case .streamed: return try StreamedChurnScene()
            }
        }
    }

    enum RetentionModel: String, CaseIterable {
        case app
        case stress
    }

    /// One scene under one retention model, over the counted ticks.
    struct Result {
        let scene: SceneKind
        let retention: RetentionModel
        let ticks: Int
        /// Chunks in the published incremental dirty lists, summed.
        let dirtyChunks: Int
        let chunkArrayAllocations: UInt64
        let chunkArrayBytes: UInt64
        let allBytes: UInt64
        let medianTickNanoseconds: Int64

        var dirtyPerTick: Double { Double(dirtyChunks) / Double(ticks) }
        var allocationsPerDirtyChunk: Double { Double(chunkArrayAllocations) / Double(dirtyChunks) }
        var bytesPerDirtyChunk: Double { Double(chunkArrayBytes) / Double(dirtyChunks) }

        var allBytesPerTick: Double { Double(allBytes) / Double(ticks) }

        /// False only for a budgeted line over one of its budgets.
        var passes: Bool {
            retention != .app
                || (allocationsPerDirtyChunk <= allocationsPerDirtyChunkBudget
                    && bytesPerDirtyChunk <= bytesPerDirtyChunkBudget
                    && allBytesPerTick <= scene.allBytesPerTickBudget)
        }

        var line: String {
            let budget: String
            let allBytesBudget: String
            let verdict: String
            switch retention {
            case .app:
                budget = "allocsPerDirtyChunk<=\(allocationsPerDirtyChunkBudget),"
                    + "bytesPerDirtyChunk<=\(Int(bytesPerDirtyChunkBudget))"
                allBytesBudget = "\(Int(scene.allBytesPerTickBudget))"
                verdict = passes ? "pass" : "FAIL"
            case .stress:
                budget = "none"
                allBytesBudget = "-"
                verdict = "info"
            }
            func perTick(_ total: UInt64) -> String {
                String(format: "%.2f", Double(total) / Double(ticks))
            }
            return "snapshot-churn \(scene.rawValue) retention=\(retention.rawValue) ticks=\(ticks) "
                + "dirtyPerTick=\(String(format: "%.2f", dirtyPerTick)) "
                + "chunkArrayAllocsPerTick=\(perTick(chunkArrayAllocations)) "
                + "chunkArrayBytesPerTick=\(perTick(chunkArrayBytes)) "
                + "allBytesPerTick=\(perTick(allBytes)) "
                + "allocsPerDirtyChunk=\(String(format: "%.3f", allocationsPerDirtyChunk)) "
                + "bytesPerDirtyChunk=\(String(format: "%.0f", bytesPerDirtyChunk)) "
                + "medianTickNs=\(medianTickNanoseconds) budget=\(budget) "
                + "allBytesBudget=\(allBytesBudget) verdict=\(verdict)"
        }
    }

    /// Runs every scene under every retention model: first the timed passes,
    /// without the meter's hook, then the counted passes.
    static func run(warmupTicks: Int = warmupTicks, countedTicks: Int = countedTicks) throws -> [Result] {
        precondition(warmupTicks > 0 && countedTicks > 0, "the guard needs warm-up and counted ticks")
        let cases = SceneKind.allCases.flatMap { scene in RetentionModel.allCases.map { (scene, $0) } }

        let clock = ContinuousClock()
        let medians = try cases.map { scene, retention in
            var durations: [Duration] = []
            durations.reserveCapacity(countedTicks)
            _ = try drive(scene, retention: retention, warmupTicks: warmupTicks, countedTicks: countedTicks) { tick in
                durations.append(try clock.measure(tick))
            }
            let median = durations.sorted()[durations.count / 2].components
            return median.seconds * 1_000_000_000 + median.attoseconds / 1_000_000_000
        }

        let meter = try AllocationMeter()
        defer { meter.remove() }
        try meter.verifyChunkArrayCalibration(cellCount: Simulation.chunkWidth * Simulation.chunkWidth)
        let results = try zip(cases, medians).map { scenario, median in
            var allocations: UInt64 = 0
            var chunkArrayBytes: UInt64 = 0
            var allBytes: UInt64 = 0
            let dirtyChunks = try drive(scenario.0, retention: scenario.1, warmupTicks: warmupTicks,
                                        countedTicks: countedTicks) { tick in
                let count = try meter.count(tick)
                allocations += count.watchedAllocations
                chunkArrayBytes += count.watchedBytes
                allBytes += count.bytes
            }
            return Result(scene: scenario.0, retention: scenario.1, ticks: countedTicks,
                          dirtyChunks: dirtyChunks, chunkArrayAllocations: allocations,
                          chunkArrayBytes: chunkArrayBytes, allBytes: allBytes,
                          medianTickNanoseconds: median)
        }
        try meter.verifyCalibration()
        return results
    }

    /// Builds a fresh scene, warms it up and hands each counted tick's step,
    /// publish and retention rotation to `measure`.
    /// - Returns: the dirty chunks published during the counted ticks.
    /// - Throws: `SnapshotChurnError` when the scene cannot vouch for the
    ///   numbers, or what the scene or `measure` throws.
    private static func drive(_ kind: SceneKind, retention model: RetentionModel, warmupTicks: Int,
                              countedTicks: Int, measure: (() throws -> Void) throws -> Void) throws -> Int {
        try driveSteps(kind, retention: model, warmupTicks: warmupTicks,
                       countedTicks: countedTicks) { scene, retention, index in
            func step() throws {
                retention.publish(try scene.publish(), atTick: index)
            }
            if index < warmupTicks {
                try step()
            } else {
                try measure(step)
            }
        }
    }

    /// Builds a fresh scene and runs `step` for every warm-up and counted
    /// tick, after the tick's pour, then checks the tick as `drive` does.
    /// `step` steps the scene and publishes into the retention; it gets the
    /// zero-based tick index, warm-up ticks first.
    /// - Returns: the dirty chunks published during the counted ticks.
    /// - Throws: `SnapshotChurnError` when the scene cannot vouch for the
    ///   numbers, or what the scene or `step` throws.
    static func driveSteps(_ kind: SceneKind, retention model: RetentionModel, warmupTicks: Int, countedTicks: Int,
                           step: (any ChurnScene, inout Retention, Int) throws -> Void) throws -> Int {
        let scene = try kind.makeScene()
        let name = kind.rawValue
        var retention = Retention(model: model)
        var residency: [Set<ChunkPosition>] = []
        var dirtyChunks = 0
        for index in 0..<(warmupTicks + countedTicks) {
            try scene.pour()
            let tick = scene.currentTick
            try step(scene, &retention, index)
            guard scene.currentTick == tick + 1 else {
                throw SnapshotChurnError.tickNotAdvanced(scene: name, tick: tick)
            }
            guard scene.isPlaying else {
                throw SnapshotChurnError.runEnded(scene: name, tick: tick)
            }
            guard let newest = retention.front?.incremental else {
                preconditionFailure("a step publishes")
            }
            let chunks = [newest.allKeys, scene.residentChunks]
            if index >= warmupTicks {
                guard chunks == residency else {
                    throw SnapshotChurnError.residencyChanged(scene: name, tick: tick)
                }
                dirtyChunks += newest.dirty.count
            }
            residency = chunks
        }
        guard dirtyChunks >= countedTicks else {
            throw SnapshotChurnError.tooFewDirtyChunks(scene: name, dirtyChunks: dirtyChunks, ticks: countedTicks)
        }
        return dirtyChunks
    }
}

/// What the app's worker publishes for one tick.
struct PublishedTick {
    let snapshot: SimulationSnapshot
    let incremental: IncrementalSnapshot
}

/// The published values the app's threads still hold after a publish.
struct Retention {
    private static let pendingCapacity = 8

    let model: SnapshotChurnBenchmark.RetentionModel
    private(set) var front: PublishedTick?
    private var back: PublishedTick?
    private var mainHeld: PublishedTick?
    /// Publishes the main thread has not read yet (`stress` only).
    private var pending: [PublishedTick] = []

    init(model: SnapshotChurnBenchmark.RetentionModel) {
        self.model = model
        pending.reserveCapacity(Self.pendingCapacity)
    }

    mutating func publish(_ published: PublishedTick, atTick index: Int) {
        let previousFront = front
        back = previousFront
        front = published
        switch model {
        case .app:
            mainHeld = previousFront
        case .stress:
            pending.append(published)
            // Every second publish is read, except the one inside the pump
            // that every 16th tick starts.
            if index % 2 == 1 && index % 16 != 15 {
                mainHeld = pending.last
                pending.removeAll(keepingCapacity: true)
            }
        }
    }
}

/// A closed solid basin inside one chunk that takes water below its lid. Its
/// inside holds more cells than the guard pours.
private struct Basin {
    private static let width = 40
    private static let height = 30

    let chunk: ChunkPosition

    private var originX: Int { chunk.x * Simulation.chunkWidth + 12 }
    private var originY: Int { chunk.y * Simulation.chunkWidth + 17 }

    var pourCell: CellPosition {
        CellPosition(x: originX + Self.width / 2, y: originY + Self.height - 3)
    }

    /// Clears the basin's rectangle and then draws its floor, lid and walls,
    /// as strokes of the smallest brush applied in order.
    func draw(_ stroke: (CellPosition, CellPosition, Material) throws -> Void) rethrows {
        let maxX = originX + Self.width - 1
        let maxY = originY + Self.height - 1
        for y in originY...maxY {
            try stroke(CellPosition(x: originX, y: y), CellPosition(x: maxX, y: y), .empty)
        }
        for y in [originY, maxY] {
            try stroke(CellPosition(x: originX, y: y), CellPosition(x: maxX, y: y), .solid)
        }
        for x in [originX, maxX] {
            try stroke(CellPosition(x: x, y: originY), CellPosition(x: x, y: maxY), .solid)
        }
    }
}

protocol ChurnScene: AnyObject {
    var currentTick: UInt64 { get }
    /// False once the run stops stepping.
    var isPlaying: Bool { get }
    /// Chunks resident in a streamed world; empty otherwise.
    var residentChunks: Set<ChunkPosition> { get }
    /// Queues this tick's water cell.
    func pour() throws
    /// Steps once and returns what the app's worker would publish.
    func publish() throws -> PublishedTick
    /// Does what `publish` does, handing each window of it, in order, to
    /// `measure` (`--snapshot-attribution`).
    func publishPhased(measure: (SnapshotAttributionPhase, () throws -> Void) throws -> Void) throws -> PublishedTick
    /// One more build of the simulation's snapshot, outside the app's path.
    func probeSnapshot() -> SimulationSnapshot
}

/// A cave run on the app's phased schedule, stepped and published as the app
/// steps a cave run.
final class CaveChurnScene: ChurnScene {
    private var run: CaveRun
    /// The app's active region for a 1343x767-point view centred on the
    /// character, which does not move.
    private let activeChunks: ChunkRegion
    private let basin: Basin

    var currentTick: UInt64 { run.currentTick }
    var isPlaying: Bool { run.outcome == .playing }
    var residentChunks: Set<ChunkPosition> { [] }

    init() throws {
        var run = try CaveRun(seed: 42, width: 256, height: 128, schedule: .phased(workers: 4))
        let extents = run.world.extents
        let center = run.character.cameraCenter
        guard let view = FixtureViewport(drawableWidth: 1343, drawableHeight: 767),
              let clamped = FixtureViewport(
                  drawableWidth: view.width, drawableHeight: view.height, center: center, longEdgeCells: 300,
                  worldBounds: FixtureViewport.CellRange(x: extents.minX...extents.maxX,
                                                         y: extents.minY...extents.maxY)) else {
            throw BenchmarkError.viewportCreationFailed
        }
        activeChunks = clamped.activeChunks

        // The chunk beside the character's, on the side the world continues.
        let home = ChunkPosition(cell: center)
        let rightEdge = (home.x + 2) * Simulation.chunkWidth - 1
        basin = Basin(chunk: ChunkPosition(x: rightEdge <= extents.maxX ? home.x + 1 : home.x - 1, y: home.y))
        guard activeChunks.contains(basin.chunk) else {
            throw SnapshotChurnError.basinNotSimulated(scene: SnapshotChurnBenchmark.SceneKind.cave.rawValue)
        }
        try basin.draw { start, end, material in
            try run.enqueuePaintStroke(from: start, to: end, radius: 1, material: material)
        }
        self.run = run
    }

    func pour() throws {
        try run.paint(.water, at: basin.pourCell)
    }

    func publish() throws -> PublishedTick {
        try run.advance(horizontal: 0, jump: false, activeChunks: activeChunks)
        let published = PublishedTick(snapshot: run.simulation.snapshot, incremental: run.incrementalSnapshot)
        _ = run.takeDirtyChunks()
        _ = run.takeRemovedChunks()
        return published
    }

    func publishPhased(measure: (SnapshotAttributionPhase, () throws -> Void) throws -> Void) throws -> PublishedTick {
        try measure(.advance) {
            try run.advance(horizontal: 0, jump: false, activeChunks: activeChunks)
        }
        var snapshot: SimulationSnapshot?
        try measure(.snapshot) {
            snapshot = run.simulation.snapshot
        }
        var incremental: IncrementalSnapshot?
        try measure(.incrementalSnapshot) {
            incremental = run.incrementalSnapshot
        }
        try measure(.drain) {
            _ = run.takeDirtyChunks()
            _ = run.takeRemovedChunks()
        }
        guard let snapshot, let incremental else {
            preconditionFailure("every window runs")
        }
        return PublishedTick(snapshot: snapshot, incremental: incremental)
    }

    func probeSnapshot() -> SimulationSnapshot {
        run.simulation.snapshot
    }
}

/// A streamed run whose character stands still, stepped and published as the
/// app steps a streamed run.
final class StreamedChurnScene: ChurnScene {
    private var run: StreamedRun
    private var camera: StreamedRunCamera
    private let basin: Basin

    var currentTick: UInt64 { run.currentTick }
    var isPlaying: Bool { true }
    var residentChunks: Set<ChunkPosition> { run.residentChunks }

    init() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: StreamingBenchmark.seed, workers: StreamingBenchmark.workerCount) {
            camera.residency(focus: $0)
        }
        let home = ChunkPosition(cell: run.spawn)
        basin = Basin(chunk: ChunkPosition(x: home.x + 1, y: home.y))
        try basin.draw { start, end, material in
            try run.enqueuePaintStroke(from: start, to: end, radius: 1, material: material)
        }
        self.run = run
        self.camera = camera
    }

    func pour() throws {
        guard try run.paint(.water, at: basin.pourCell) else {
            throw SnapshotChurnError.pourRefused(scene: SnapshotChurnBenchmark.SceneKind.streamed.rawValue,
                                                 tick: run.currentTick)
        }
    }

    func publish() throws -> PublishedTick {
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        return PublishedTick(snapshot: run.snapshot, incremental: run.incrementalSnapshot)
    }

    /// The advance window holds the run's own snapshot build
    /// (`StreamedRun.advance` stores `world.snapshot`) and the read of it.
    func publishPhased(measure: (SnapshotAttributionPhase, () throws -> Void) throws -> Void) throws -> PublishedTick {
        var snapshot: SimulationSnapshot?
        try measure(.advance) {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
            snapshot = run.snapshot
        }
        var incremental: IncrementalSnapshot?
        try measure(.incrementalSnapshot) {
            incremental = run.incrementalSnapshot
        }
        guard let snapshot, let incremental else {
            preconditionFailure("every window runs")
        }
        return PublishedTick(snapshot: snapshot, incremental: incremental)
    }

    func probeSnapshot() -> SimulationSnapshot {
        run.world.snapshot
    }
}

/// Runs `--snapshot-churn`: prints every line and exits 1 when a budgeted line
/// is over budget. A scene or meter failure throws.
func runSnapshotChurnMode() throws {
    let results = try SnapshotChurnBenchmark.run()
    for result in results {
        print(result.line)
    }
    if results.contains(where: { !$0.passes }) {
        exit(1)
    }
}
