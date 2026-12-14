/// `SimBenchmark --streaming [--screenshots <dir>]`: drives a `StreamedWorld`
/// along a scripted focus path (a full descent along the guide corridor, a
/// short climb, a move to the left edge and a full-width traverse) at the
/// declared camera speed, and measures each tick (streaming step plus
/// `Simulation.advance(activeChunks:)`, then the `StreamedCreatures` step
/// against a character at the focus), the snapshot publish proxy, chunk
/// generation, residency peaks, acting-cell load, the live creature count
/// and memory against the streamed-world budget, and each depth band's
/// acting-cell growth (`StreamingGrowth`). With a directory it writes PNG
/// screenshots of the live resident snapshot at fixed capture points.
///
/// Wall-clock timing, RSS and load average are harness-only measurements of
/// the local Mac; the simulation core reads no clock.

import Foundation
import GamePresentation
import SimulationCore

enum StreamingBenchmark {
    static let seed: UInt64 = 0x5717_EA3D_0000_0001
    static let tickBudgetMicroseconds: UInt64 = 8_000
    static let generationBudgetMicroseconds: UInt64 = 500
    /// Timed generations per generated chunk; the fastest is the sample.
    static let generationRepetitions = 3
    static let memoryGrowthLimitMiB = 128
    /// Screenshot drawable size: 509 × 318 cells at two pixels per cell.
    static let screenshotDrawableWidth = 1_018.0
    static let screenshotDrawableHeight = 636.0
    /// Rows of the climb after the descent, and the traverse row.
    static let traverseY = -32_256
    /// Band captures look for at least this many distinct materials (empty
    /// included), and the run fails when no capture shows that many.
    static let varietyMaterials = 3
    /// Rows a band capture keeps clear of each end of the band's nominal
    /// depth, so its 318-row view shows that band only.
    static let bandCaptureInset = 288
    /// Worker count of the phased schedule the streamed benchmarks run on.
    /// Mirrors `SimulationWorker.hostPhasedWorkerCount`, which `SimBenchmark`
    /// cannot import from the app host.
    static let workerCount = ProcessInfo.processInfo.activeProcessorCount >= 2 ? 2 : 1

    /// The scripted focus path: `start` (the initial recenter), then one
    /// focus per tick. Every step moves at most `maxFocusStepPerTick` cells
    /// per axis and stays inside the world.
    struct Path: Equatable {
        let start: CellPosition
        let steps: [CellPosition]
        /// Ticks of the descent from the top row to the bottom row.
        let descentTicks: Int
        /// Index in `steps` of the first tick of the full-width traverse.
        let traverseStartIndex: Int
        var traverseTicks: Int { steps.count - traverseStartIndex }
    }

    static func path(generator: StreamedWorldGenerator) -> Path {
        let step = StreamedWorld.maxFocusStepPerTick
        let world = StreamedWorld.worldCells
        func toward(_ value: Int, _ target: Int) -> Int {
            value + max(-step, min(step, target - value))
        }
        let start = CellPosition(x: generator.corridorCenterX(atY: world.maxY), y: world.maxY)
        var steps: [CellPosition] = []
        var focus = start
        // Descent along the corridor, x clamped to the step.
        while focus.y > world.minY {
            let y = max(world.minY, focus.y - step)
            focus = CellPosition(x: toward(focus.x, generator.corridorCenterX(atY: y)), y: y)
            steps.append(focus)
        }
        let descentTicks = steps.count
        // Climb to the traverse row, then move to the left edge.
        while focus.y < traverseY {
            focus = CellPosition(x: focus.x, y: toward(focus.y, traverseY))
            steps.append(focus)
        }
        while focus.x > world.minX {
            focus = CellPosition(x: toward(focus.x, world.minX), y: focus.y)
            steps.append(focus)
        }
        let traverseStartIndex = steps.count
        while focus.x < world.maxX {
            focus = CellPosition(x: toward(focus.x, world.maxX), y: focus.y)
            steps.append(focus)
        }
        return Path(start: start, steps: steps, descentTicks: descentTicks, traverseStartIndex: traverseStartIndex)
    }

    /// One screenshot capture point.
    struct Capture: Equatable {
        let label: String
        let center: CellPosition
        let materials: Int
        let crosses512: String
        let path: String?

        var depth: Int { -1 - center.y }

        var line: String {
            "STREAMING_SCREENSHOT LABEL=\(label) CENTER=\(center.x),\(center.y) DEPTH=\(depth) " +
                "MATERIALS=\(materials) CROSSES_512=\(crosses512) PATH=\(path ?? "none")"
        }
    }

    /// The labels every run must capture, in capture order: one per depth
    /// band on the descent (`band0`...), then the traverse, which runs left to
    /// right, so e at x = 8,192 comes before d at x = 16,000.
    static let captureLabels = (0..<StreamedWorldGenerator.bandCount).map(bandCaptureLabel) + ["e", "d"]

    static func bandCaptureLabel(_ band: Int) -> String { "band\(band)" }

    /// The descent depths band `band` is captured at: its nominal depth
    /// without `bandCaptureInset` rows at either end.
    static func bandCaptureDepths(band: Int) -> ClosedRange<Int> {
        let nominal = StreamedWorldGenerator.nominalDepths(band: band)
        return (nominal.lowerBound + bandCaptureInset)...(nominal.upperBound - bandCaptureInset)
    }

    struct Result {
        var workers = 0
        var fillChunks = 0
        var fillMilliseconds: UInt64 = 0
        var totalTicks = 0
        var descentTicks = 0
        var traverseTicks = 0
        var tick = Percentiles()
        var descentFirst10P95: UInt64 = 0
        var descentLast10P95: UInt64 = 0
        var publishP50: UInt64 = 0
        var publishP95: UInt64 = 0
        var generationChunks = 0
        var generation = Percentiles()
        var peakGenerationChunks = 0
        var peakSimulationChunks = 0
        var peakAllocatedChunks = 0
        var peakResidentCells = 0
        var peakActingCells = 0
        var actingCellsP95 = 0
        var creatures = CreatureLoad()
        var rssAfterFillMiB = 0
        var rssEndMiB = 0
        var loadAverages: [Double] = [0, 0, 0]
        var screenshotsRequested = false
        var captures: [Capture] = []
        /// Incomplete until the run measures every band, so an unset report fails.
        var growth = StreamingGrowth.Report()

        var memoryGrowthMiB: Int { rssEndMiB - rssAfterFillMiB }

        /// Failure reasons; empty when the run passes.
        var failures: [String] {
            var reasons: [String] = []
            if tick.p95 > StreamingBenchmark.tickBudgetMicroseconds { reasons.append("P95") }
            if generation.p95 > StreamingBenchmark.generationBudgetMicroseconds { reasons.append("GENERATION_P95") }
            if peakGenerationChunks > StreamedWorld.maxResidentGenerationChunks
                || peakSimulationChunks > StreamedWorld.maxResidentSimulationChunks
                || peakAllocatedChunks > StreamedWorld.maxResidentSimulationChunks
                || peakResidentCells > StreamedWorld.maxResidentCells {
                reasons.append("CEILING")
            }
            if peakActingCells > StreamedWorld.maxActingCellsInSimulatedRegion { reasons.append("ACTING_CEILING") }
            reasons.append(contentsOf: creatures.failures)
            if memoryGrowthMiB > StreamingBenchmark.memoryGrowthLimitMiB { reasons.append("MEMORY") }
            let captured = Set(captures.map(\.label))
            if !StreamingBenchmark.captureLabels.allSatisfy(captured.contains)
                || (screenshotsRequested && captures.contains { $0.path == nil }) {
                reasons.append("SCREENSHOT_MISSING")
            }
            if !captures.contains(where: { $0.materials >= StreamingBenchmark.varietyMaterials }) {
                reasons.append("MATERIAL_VARIETY")
            }
            if !growth.isComplete { reasons.append("GROWTH_UNMEASURED") }
            return reasons
        }

        var lines: [String] {
            let world = StreamedWorld.worldCells
            var lines = [
                "STREAMING_WORLD WIDTH=\(world.maxX - world.minX + 1) HEIGHT=\(world.maxY - world.minY + 1) " +
                    "SIM_CHUNK_SLOTS=\(StreamedWorld.worldChunks.chunkCount) " +
                    "SEED=\(String(format: "%016llx", StreamingBenchmark.seed)) " +
                    "CAMERA_SPEED=\(StreamedWorld.maxFocusStepPerTick) INSTALL_CAP=\(StreamedWorld.maxInstallsPerTick) " +
                    "WANTED_RADIUS=\(StreamedWorld.wantedRadius) KEEP_RADIUS=\(StreamedWorld.keepRadius) " +
                    "SIMULATED_RADIUS=\(StreamedWorld.simulatedRadius) WORKERS=\(workers)",
                "STREAMING_FILL CHUNKS=\(fillChunks) MS=\(fillMilliseconds)",
                "STREAMING_TICKS TOTAL=\(totalTicks) DESCENT=\(descentTicks) TRAVERSE=\(traverseTicks) " +
                    "P50_TICK_US=\(tick.p50) P95_TICK_US=\(tick.p95) P99_TICK_US=\(tick.p99) MAX_TICK_US=\(tick.max)",
                "STREAMING_DESCENT FIRST10PCT_P95_TICK_US=\(descentFirst10P95) LAST10PCT_P95_TICK_US=\(descentLast10P95)",
                "STREAMING_PUBLISH_PROXY P50_US=\(publishP50) P95_US=\(publishP95)",
                "STREAMING_GENERATION CHUNKS=\(generationChunks) P50_US=\(generation.p50) " +
                    "P95_US=\(generation.p95) MAX_US=\(generation.max)",
                "STREAMING_PEAKS GEN_CHUNKS=\(peakGenerationChunks)/\(StreamedWorld.maxResidentGenerationChunks) " +
                    "SIM_CHUNKS=\(peakSimulationChunks)/\(StreamedWorld.maxResidentSimulationChunks) " +
                    "ALLOCATED_CHUNKS=\(peakAllocatedChunks)/\(StreamedWorld.maxResidentSimulationChunks) " +
                    "RESIDENT_CELLS=\(peakResidentCells)/\(StreamedWorld.maxResidentCells) " +
                    "ACTING_CELLS=\(peakActingCells)/\(StreamedWorld.maxActingCellsInSimulatedRegion) " +
                    "ACTING_CELLS_P95=\(actingCellsP95)",
                creatures.line(prefix: "STREAMING_CREATURES"),
                "STREAMING_MEMORY RSS_AFTER_FILL_MIB=\(rssAfterFillMiB) RSS_END_MIB=\(rssEndMiB) " +
                    "GROWTH_MIB=\(memoryGrowthMiB) LIMIT_MIB=\(StreamingBenchmark.memoryGrowthLimitMiB)",
                "STREAMING_LOAD " + zip(["LOADAVG_1M", "LOADAVG_5M", "LOADAVG_15M"], loadAverages)
                    .map { "\($0)=\(String(format: "%.2f", $1))" }.joined(separator: " "),
            ]
            lines.append(contentsOf: captures.map(\.line))
            lines.append(contentsOf: growth.lines)
            let failures = failures
            lines.append(failures.isEmpty ? "STREAMING_RESULT PASS"
                                          : "STREAMING_RESULT FAIL REASONS=\(failures.joined(separator: ","))")
            return lines
        }
    }

    /// The creature population a streamed benchmark steps each tick: the
    /// most creatures alive at once, the ticks with at least one alive, and
    /// the distinct creatures seen dead (each stays listed through its death
    /// pose, so a death between samples is still seen).
    struct CreatureLoad: Equatable {
        var peakLive = 0
        var ticksWithCreatures = 0
        var killedIds: Set<UInt64> = []

        mutating func sample(_ creatures: [Creature]) {
            var live = 0
            for creature in creatures {
                if creature.alive {
                    live += 1
                } else {
                    killedIds.insert(creature.id)
                }
            }
            peakLive = max(peakLive, live)
            if live > 0 { ticksWithCreatures += 1 }
        }

        /// `NO_CREATURES` when none was ever alive, `CREATURE_CEILING` when
        /// more than `StreamedCreatures.maxLiveCreatures` were.
        var failures: [String] {
            if peakLive == 0 { return ["NO_CREATURES"] }
            return peakLive > StreamedCreatures.maxLiveCreatures ? ["CREATURE_CEILING"] : []
        }

        func line(prefix: String) -> String {
            "\(prefix) PEAK_LIVE=\(peakLive)/\(StreamedCreatures.maxLiveCreatures) " +
                "TICKS_WITH_CREATURES=\(ticksWithCreatures) KILLED=\(killedIds.count)"
        }
    }

    /// p50, p95, p99 and max at 0-based sorted indices count / 2,
    /// Int(count × 0.95) and Int(count × 0.99), clamped.
    struct Percentiles: Equatable {
        var p50: UInt64 = 0
        var p95: UInt64 = 0
        var p99: UInt64 = 0
        var max: UInt64 = 0

        init() {}

        init(_ samples: [UInt64]) {
            guard !samples.isEmpty else { return }
            let sorted = samples.sorted()
            func at(_ fraction: Double) -> UInt64 {
                sorted[Swift.min(sorted.count - 1, Int(Double(sorted.count) * fraction))]
            }
            p50 = sorted[sorted.count / 2]
            p95 = at(0.95)
            p99 = at(0.99)
            max = sorted[sorted.count - 1]
        }
    }

    // MARK: - Running

    /// Runs the scripted path and returns the measurements. Writes PNGs into
    /// `screenshotsDirectory` when given.
    static func run(screenshotsDirectory: String?, workers: Int = workerCount) throws -> Result {
        var result = Result()
        result.screenshotsRequested = screenshotsDirectory != nil
        if let screenshotsDirectory {
            try FileManager.default.createDirectory(atPath: screenshotsDirectory, withIntermediateDirectories: true)
        }
        var world = try StreamedWorld(seed: seed, workers: workers, pregeneration: false)
        result.workers = world.workerCount
        let path = path(generator: world.generator)
        result.descentTicks = path.descentTicks
        result.traverseTicks = path.traverseTicks
        result.totalTicks = path.steps.count

        let fillStart = nowMicroseconds()
        let fill = try world.recenter(on: path.start)
        result.fillMilliseconds = (nowMicroseconds() - fillStart) / 1_000
        result.fillChunks = fill.installed.count
        record(fill.stats, into: &result)
        result.rssAfterFillMiB = Int(SnapshotMetrics.peakMemoryMiB())

        var installed = fill.installed
        var creatures = StreamedCreatures()
        var tickSamples: [UInt64] = []
        var publishSamples: [UInt64] = []
        var actingSamples: [Int] = []
        tickSamples.reserveCapacity(path.steps.count)
        publishSamples.reserveCapacity(path.steps.count)
        actingSamples.reserveCapacity(path.steps.count)
        var pending = captureLabels
        var growth = StreamingGrowth(generator: world.generator)

        for (index, focus) in path.steps.enumerated() {
            let t0 = nowMicroseconds()
            let report = try world.advance(focus: focus)
            _ = creatures.advance(world: &world, character: FixtureCharacter(position: focus), stepCreatures: true)
            let t1 = nowMicroseconds()
            let snapshot = world.snapshot
            let t2 = nowMicroseconds()
            tickSamples.append(t1 - t0)
            publishSamples.append(t2 - t1)
            actingSamples.append(report.stats.actingCellsInSimulatedRegion)
            result.creatures.sample(creatures.creatures)
            installed.append(contentsOf: report.installed.filter { !report.installedFromStore.contains($0) })
            record(report.stats, into: &result)
            growth.sample(tick: index, focus: focus, region: world.simulatedRegion,
                          live: report.stats.actingCellsInSimulatedRegion, isResident: { world.isResident($0) })

            // Every pending label is checked, so each capture fires in its own
            // window whether or not an earlier label has fired.
            for label in pending {
                guard let capture = try capture(label, at: index, focus: focus, path: path, snapshot: snapshot,
                                                directory: screenshotsDirectory) else { continue }
                result.captures.append(capture)
                pending.removeAll { $0 == label }
            }
        }
        result.growth = growth.report

        result.tick = Percentiles(tickSamples)
        let tenth = (path.descentTicks + 9) / 10
        result.descentFirst10P95 = Percentiles(Array(tickSamples[0..<tenth])).p95
        result.descentLast10P95 = Percentiles(Array(tickSamples[(path.descentTicks - tenth)..<path.descentTicks])).p95
        let publish = Percentiles(publishSamples)
        result.publishP50 = publish.p50
        result.publishP95 = publish.p95
        result.peakActingCells = actingSamples.max() ?? 0
        result.actingCellsP95 = Int(Percentiles(actingSamples.map { UInt64($0) }).p95)
        result.rssEndMiB = Int(SnapshotMetrics.peakMemoryMiB())

        // Generation re-timed per installed (generated) chunk after the run,
        // as the fastest of `generationRepetitions` runs, so the sample is
        // the generation cost rather than scheduling noise of a loaded Mac.
        var generationSamples: [UInt64] = []
        generationSamples.reserveCapacity(installed.count)
        for position in installed {
            var fastest = UInt64.max
            for _ in 0..<generationRepetitions {
                let start = nowMicroseconds()
                let content = world.generator.simulationChunkContent(at: position)
                fastest = min(fastest, nowMicroseconds() - start)
                precondition(content.position == position)
            }
            generationSamples.append(fastest)
        }
        result.generationChunks = generationSamples.count
        result.generation = Percentiles(generationSamples)

        var loads = [Double](repeating: 0, count: 3)
        if getloadavg(&loads, 3) == 3 { result.loadAverages = loads }
        return result
    }

    private static func record(_ stats: StreamedWorld.Stats, into result: inout Result) {
        result.peakGenerationChunks = max(result.peakGenerationChunks, stats.residentGenerationChunks)
        result.peakSimulationChunks = max(result.peakSimulationChunks, stats.residentSimulationChunks)
        result.peakAllocatedChunks = max(result.peakAllocatedChunks, stats.allocatedSimulationChunks)
        result.peakResidentCells = max(result.peakResidentCells, stats.residentCells)
    }

    /// Takes capture `label` when tick `index` reaches its capture point. A
    /// band capture fires on the first descent tick inside
    /// `bandCaptureDepths(band:)` whose view shows `varietyMaterials`
    /// materials, else on the last descent tick inside them.
    private static func capture(_ label: String, at index: Int, focus: CellPosition, path: Path,
                                snapshot: SimulationSnapshot, directory: String?) throws -> Capture? {
        let isDescent = index < path.descentTicks
        let isTraverse = index >= path.traverseStartIndex
        var acceptsAnyView = true
        if let band = (0..<StreamedWorldGenerator.bandCount).first(where: { bandCaptureLabel($0) == label }) {
            let window = bandCaptureDepths(band: band)
            guard isDescent, window.contains(-1 - focus.y) else { return nil }
            acceptsAnyView = index + 1 == path.descentTicks || !window.contains(-1 - path.steps[index + 1].y)
        } else {
            switch label {
            case "d": guard isTraverse, focus.x >= 16_000 else { return nil }
            case "e": guard isTraverse, focus.x >= 8_192 else { return nil }
            default: return nil
            }
        }
        let viewport = try viewport(at: focus)
        let materials = visibleMaterials(snapshot, viewport: viewport)
        guard materials.count >= varietyMaterials || acceptsAnyView else { return nil }
        var written: String?
        if let directory {
            let file = URL(fileURLWithPath: directory).appendingPathComponent("\(label).png").standardizedFileURL.path
            try PNGWriter.write(FixturePixels.rgba(snapshot: snapshot, viewport: viewport),
                                width: viewport.columns, height: viewport.rows, to: file)
            written = file
        }
        return Capture(label: label, center: viewport.center, materials: materials.count,
                       crosses512: crossings(viewport.visibleCellRange), path: written)
    }

    static func viewport(at focus: CellPosition) throws -> FixtureViewport {
        guard let viewport = FixtureViewport(drawableWidth: screenshotDrawableWidth,
                                             drawableHeight: screenshotDrawableHeight, center: focus) else {
            throw BenchmarkError.viewportCreationFailed
        }
        return viewport
    }

    /// Distinct materials, empty included, of the cells the viewport shows.
    static func visibleMaterials(_ snapshot: SimulationSnapshot, viewport: FixtureViewport) -> Set<Material> {
        let range = viewport.visibleCellRange
        let visible = viewport.visibleChunks
        var materials: Set<Material> = []
        var allocatedCells = 0
        for y in visible.y {
            for x in visible.x {
                guard let chunk = snapshot.chunks.chunk(at: ChunkPosition(x: x, y: y)) else { continue }
                let cells = chunk.cells
                for (index, material) in cells.enumerated() {
                    let cellX = x * Simulation.chunkWidth + index % Simulation.chunkWidth
                    let cellY = y * Simulation.chunkWidth + index / Simulation.chunkWidth
                    guard range.contains(CellPosition(x: cellX, y: cellY)) else { continue }
                    materials.insert(material)
                    allocatedCells += 1
                }
            }
        }
        if allocatedCells < range.x.count * range.y.count { materials.insert(.empty) }
        return materials
    }

    /// Which 512-cell generation-chunk boundaries the visible cells cross.
    static func crossings(_ range: FixtureViewport.CellRange) -> String {
        let width = StreamedWorld.generationChunkWidth
        func generationIndex(_ cell: Int) -> Int {
            cell >= 0 ? cell / width : -((-cell - 1) / width) - 1
        }
        func crosses(_ values: ClosedRange<Int>) -> Bool {
            generationIndex(values.lowerBound) != generationIndex(values.upperBound)
        }
        switch (crosses(range.x), crosses(range.y)) {
        case (true, true): return "xy"
        case (true, false): return "x"
        case (false, true): return "y"
        case (false, false): return "none"
        }
    }
}

/// Runs `--streaming`, prints every line and exits 1 when the run fails.
func runStreamingMode(screenshotsDirectory: String?) throws {
    let result = try StreamingBenchmark.run(screenshotsDirectory: screenshotsDirectory)
    for line in result.lines {
        print(line)
    }
    if !result.failures.isEmpty {
        exit(1)
    }
}
