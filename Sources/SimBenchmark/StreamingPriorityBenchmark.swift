/// `SimBenchmark --streaming-priority`: drives a `StreamedWorld` with
/// priority-driven steps along the descent of the `--streaming` path. Each
/// tick a 509 × 286 camera centred on the focus gives the visible chunk range,
/// and one `ViewportTracker.update` over that range grown by
/// `priorityKeepGap` gives the priority map. It measures the camera step, the
/// tick (plan, simulation and apply, then the `StreamedCreatures` step against
/// a character at the focus), residency against the first tenth of the run, the
/// ceilings, the live creature count, visibility of the visible and simulated
/// chunks after every tick, and memory. It runs with the world's background
/// pre-generation on or off and counts the installs generated on the tick and
/// taken from the pre-generation cache; the generation time of the former is
/// re-timed after each tick on the tick thread (an estimate).
///
/// The tick budget is judged on tick work (`StreamingBenchmark.TickWork`): the
/// instructions the whole process retires inside each timed tick, against the
/// 8 ms budget converted at a calibrated reference rate. Wall-clock tick times
/// are printed for information and judge nothing, so a busy machine cannot
/// fail the run.
///
/// Wall-clock timing, instruction counts, RSS and load average are
/// harness-only measurements of the local Mac; the simulation core reads no
/// clock.

import Foundation
import GamePresentation
import SimulationCore

enum StreamingPriorityBenchmark {
    static let seed = StreamingBenchmark.seed
    /// Camera drawable size: 509 × 286 cells.
    static let drawableWidth = 1_920.0
    static let drawableHeight = 1_080.0
    /// Resident chunks the final count may exceed the first-tenth peak by:
    /// one row and one column of the 19 × 16 keep shell, since the view's
    /// cover alternates between 8 and 9 columns and 5 and 6 rows.
    static let residentSlack = 34

    /// The camera wiring a host uses for priority steps: one `FixtureViewport`
    /// per step centred on the focus and one `ViewportTracker.update` per step
    /// over the visible range grown by `priorityKeepGap`. Each run starts with
    /// its own fresh tracker.
    struct Camera {
        struct Input {
            let focus: CellPosition
            let viewport: FixtureViewport
            let visible: ChunkRegion
            let keep: ChunkRegion
            let priorities: [ChunkPosition: ChunkPriority]
        }

        let drawableWidth: Double
        let drawableHeight: Double
        private var tracker = ViewportTracker()

        init(drawableWidth: Double = StreamingPriorityBenchmark.drawableWidth,
             drawableHeight: Double = StreamingPriorityBenchmark.drawableHeight) {
            self.drawableWidth = drawableWidth
            self.drawableHeight = drawableHeight
        }

        mutating func input(_ focus: CellPosition) throws -> Input {
            guard let viewport = FixtureViewport(drawableWidth: drawableWidth, drawableHeight: drawableHeight,
                                                 center: focus) else {
                throw BenchmarkError.viewportCreationFailed
            }
            let visible = viewport.visibleChunks
            let keep = StreamingPriorityBenchmark.grown(visible, by: StreamedWorld.priorityKeepGap)
            return Input(focus: focus, viewport: viewport, visible: visible, keep: keep,
                         priorities: tracker.update(viewport: viewport, region: keep))
        }
    }

    /// `region` grown by `gap` chunks on every side, unclipped.
    static func grown(_ region: ChunkRegion, by gap: Int) -> ChunkRegion {
        ChunkRegion(x: (region.x.lowerBound - gap)...(region.x.upperBound + gap),
                    y: (region.y.lowerBound - gap)...(region.y.upperBound + gap))
    }

    struct Result {
        var workers = 0
        var viewColumns = 0
        var viewRows = 0
        var fillChunks = 0
        var fillMilliseconds: UInt64 = 0
        var totalTicks = 0
        /// Wall-clock tick times, printed for information only.
        var tick = StreamingBenchmark.Percentiles()
        /// Instructions per timed tick; carries the `P95` verdict.
        var tickWork = StreamingBenchmark.TickWork()
        var step = StreamingBenchmark.Percentiles()
        var trackerRegionMax = 0
        var peakResident = 0
        var firstTenthPeakResident = 0
        var finalResident = 0
        var installs = 0
        var evictions = 0
        var stored = 0
        var peakGenerationChunks = 0
        var peakSimulationChunks = 0
        var peakResidentCells = 0
        var peakActingCells = 0
        var creatures = StreamingBenchmark.CreatureLoad()
        var missingVisibleTicks = 0
        var missingSimulatedTicks = 0
        var beyondKeepAtEnd = 0
        var rssAfterFillMiB = 0
        var rssEndMiB = 0
        var loadAverages: [Double] = [0, 0, 0]
        var pregeneration = true
        /// Installs generated on the tick after the fill.
        var tickGeneratedChunks = 0
        /// Re-timed generation of those installs, summed over the run.
        var tickGenerationMicroseconds: UInt64 = 0
        /// The same per tick, over every tick (0 for a tick that generated none).
        var tickGeneration = StreamingBenchmark.Percentiles()
        /// Installs taken from the pre-generation cache after the fill.
        var cacheHits = 0
        /// Most chunks cached at once.
        var peakCachedChunks = 0
        /// Worker results put into the cache after the fill.
        var workerGenerations = 0

        var memoryGrowthMiB: Int { rssEndMiB - rssAfterFillMiB }

        /// Cache hits as a percentage of the installs generated on the tick or
        /// taken from the cache; 0 when there were none.
        var hitRatePercent: Double {
            let installed = cacheHits + tickGeneratedChunks
            return installed == 0 ? 0 : Double(cacheHits) / Double(installed) * 100
        }

        /// Failure reasons in rule order; empty when the run passes.
        var failures: [String] {
            var reasons: [String] = []
            reasons.append(contentsOf: tickWork.failures)
            if peakGenerationChunks > StreamedWorld.maxResidentGenerationChunks
                || peakSimulationChunks > StreamedWorld.maxResidentSimulationChunks
                || peakResidentCells > StreamedWorld.maxResidentCells {
                reasons.append("CEILING")
            }
            if peakActingCells > StreamedWorld.maxActingCellsInSimulatedRegion { reasons.append("ACTING_CEILING") }
            reasons.append(contentsOf: creatures.failures)
            if memoryGrowthMiB > StreamingBenchmark.memoryGrowthLimitMiB { reasons.append("MEMORY") }
            if missingVisibleTicks > 0 { reasons.append("VISIBLE_MISSING") }
            if missingSimulatedTicks > 0 { reasons.append("SIMULATED_MISSING") }
            if beyondKeepAtEnd > 0 { reasons.append("BEYOND_KEEP") }
            if finalResident > firstTenthPeakResident + StreamingPriorityBenchmark.residentSlack {
                reasons.append("RESIDENT_GROWTH")
            }
            return reasons
        }

        var lines: [String] {
            let failures = failures
            let pregenerationToken = "PREGEN=\(pregeneration ? "ON" : "OFF")"
            return [
                "STREAMING_PRIORITY_WORLD SEED=\(String(format: "%016llx", StreamingPriorityBenchmark.seed)) " +
                    "VIEW=\(viewColumns)x\(viewRows) CAMERA_SPEED=\(StreamedWorld.maxFocusStepPerTick) " +
                    "INSTALL_CAP=\(StreamedWorld.maxPriorityInstallsPerTick) " +
                    "LOAD_GAP=\(StreamedWorld.priorityLoadGap) KEEP_GAP=\(StreamedWorld.priorityKeepGap) " +
                    "SIMULATED_RADIUS=\(StreamedWorld.simulatedRadius) WORKERS=\(workers) \(pregenerationToken)",
                "STREAMING_PRIORITY_FILL CHUNKS=\(fillChunks) MS=\(fillMilliseconds)",
                "STREAMING_PRIORITY_TICKS TOTAL=\(totalTicks) P50_TICK_US=\(tick.p50) P95_TICK_US=\(tick.p95) " +
                    "P99_TICK_US=\(tick.p99) MAX_TICK_US=\(tick.max)",
                tickWork.line(prefix: "STREAMING_PRIORITY_TICK_WORK"),
                "STREAMING_PRIORITY_GENERATION \(pregenerationToken) TICK_GEN_CHUNKS=\(tickGeneratedChunks) " +
                    "TICK_GEN_TOTAL_US=\(tickGenerationMicroseconds) TICK_GEN_P99_TICK_US=\(tickGeneration.p99) " +
                    "TICK_GEN_MAX_TICK_US=\(tickGeneration.max) CACHE_HITS=\(cacheHits) " +
                    "HIT_RATE_PCT=\(String(format: "%.1f", hitRatePercent)) " +
                    "CACHE_PEAK=\(peakCachedChunks)/\(StreamedWorld.maxPregeneratedChunks) " +
                    "WORKER_GENERATIONS=\(workerGenerations)",
                "STREAMING_PRIORITY_STEP P50_US=\(step.p50) P95_US=\(step.p95) MAX_US=\(step.max) " +
                    "TRACKER_REGION_MAX=\(trackerRegionMax)",
                "STREAMING_PRIORITY_RESIDENCY PEAK=\(peakResident) FIRST10PCT_PEAK=\(firstTenthPeakResident) " +
                    "FINAL=\(finalResident) SLACK=\(StreamingPriorityBenchmark.residentSlack) " +
                    "INSTALLS=\(installs) EVICTIONS=\(evictions) STORED=\(stored)",
                "STREAMING_PRIORITY_PEAKS GEN_CHUNKS=\(peakGenerationChunks)/\(StreamedWorld.maxResidentGenerationChunks) " +
                    "SIM_CHUNKS=\(peakSimulationChunks)/\(StreamedWorld.maxResidentSimulationChunks) " +
                    "RESIDENT_CELLS=\(peakResidentCells)/\(StreamedWorld.maxResidentCells) " +
                    "ACTING_CELLS=\(peakActingCells)/\(StreamedWorld.maxActingCellsInSimulatedRegion)",
                creatures.line(prefix: "STREAMING_PRIORITY_CREATURES"),
                "STREAMING_PRIORITY_VISIBILITY MISSING_VISIBLE_TICKS=\(missingVisibleTicks) " +
                    "MISSING_SIMULATED_TICKS=\(missingSimulatedTicks) BEYOND_KEEP_AT_END=\(beyondKeepAtEnd)",
                "STREAMING_PRIORITY_MEMORY RSS_AFTER_FILL_MIB=\(rssAfterFillMiB) RSS_END_MIB=\(rssEndMiB) " +
                    "GROWTH_MIB=\(memoryGrowthMiB) LIMIT_MIB=\(StreamingBenchmark.memoryGrowthLimitMiB)",
                "STREAMING_PRIORITY_LOAD " + zip(["LOADAVG_1M", "LOADAVG_5M", "LOADAVG_15M"], loadAverages)
                    .map { "\($0)=\(String(format: "%.2f", $1))" }.joined(separator: " "),
                failures.isEmpty ? "STREAMING_PRIORITY_RESULT PASS"
                                 : "STREAMING_PRIORITY_RESULT FAIL REASONS=\(failures.joined(separator: ","))",
            ]
        }
    }

    // MARK: - Running

    /// Runs the descent of `StreamingBenchmark.path(generator:)`, or its first
    /// `tickLimit` ticks, with background pre-generation on or off, and returns
    /// the measurements.
    static func run(tickLimit: Int? = nil, workers: Int = StreamingBenchmark.workerCount,
                    pregeneration: Bool = true) throws -> Result {
        var result = Result()
        var world = try StreamedWorld(seed: seed, workers: workers, pregeneration: pregeneration)
        result.workers = world.workerCount
        result.pregeneration = world.pregenerationStats.enabled
        let path = StreamingBenchmark.path(generator: world.generator)
        let steps = path.steps.prefix(min(tickLimit ?? path.descentTicks, path.descentTicks))
        result.totalTicks = steps.count
        var camera = Camera()

        let start = try camera.input(path.start)
        result.viewColumns = start.viewport.columns
        result.viewRows = start.viewport.rows
        let fillStart = nowMicroseconds()
        let fill = try world.recenter(on: path.start, visible: start.visible, priorities: start.priorities)
        result.fillMilliseconds = (nowMicroseconds() - fillStart) / 1_000
        result.fillChunks = fill.installed.count
        record(fill.stats, into: &result)
        result.rssAfterFillMiB = Int(SnapshotMetrics.peakMemoryMiB())
        let filled = world.pregenerationStats

        let firstTenth = (steps.count + 9) / 10
        var tickSamples: [UInt64] = []
        var stepSamples: [UInt64] = []
        var generationSamples: [UInt64] = []
        tickSamples.reserveCapacity(steps.count)
        stepSamples.reserveCapacity(steps.count)
        generationSamples.reserveCapacity(steps.count)
        var lastVisible = start.visible
        var creatures = StreamedCreatures()
        var meter = StreamingBenchmark.TickWorkMeter(capacity: steps.count)

        for (index, focus) in steps.enumerated() {
            let t0 = nowMicroseconds()
            let input = try camera.input(focus)
            let t1 = nowMicroseconds()
            // The counter reads stay outside the wall-clock windows.
            meter.begin()
            let tickStart = nowMicroseconds()
            let report = try world.advance(focus: focus, visible: input.visible, priorities: input.priorities)
            _ = creatures.advance(world: &world, character: FixtureCharacter(position: focus), stepCreatures: true)
            let t2 = nowMicroseconds()
            meter.end()
            stepSamples.append(t1 - t0)
            tickSamples.append(t2 - tickStart)
            result.creatures.sample(creatures.creatures)
            // Re-timed outside the timed windows: the core reads no clock.
            var generation: UInt64 = 0
            for position in world.pregenerationStats.lastStepTickGenerated {
                let start = nowMicroseconds()
                let content = world.generator.simulationChunkContent(at: position)
                generation += nowMicroseconds() - start
                precondition(content.position == position)
            }
            generationSamples.append(generation)
            result.trackerRegionMax = max(result.trackerRegionMax, input.keep.chunkCount)
            result.installs += report.installed.count
            result.evictions += report.evicted.count
            result.stored += report.stored.count
            record(report.stats, into: &result)
            result.peakActingCells = max(result.peakActingCells, report.stats.actingCellsInSimulatedRegion)
            if index < firstTenth {
                result.firstTenthPeakResident = max(result.firstTenthPeakResident,
                                                    report.stats.residentSimulationChunks)
            }
            if !input.visible.positions.allSatisfy({ !StreamedWorld.worldChunks.contains($0) || world.isResident($0) }) {
                result.missingVisibleTicks += 1
            }
            if let simulated = world.simulatedRegion, !simulated.positions.allSatisfy(world.isResident) {
                result.missingSimulatedTicks += 1
            }
            lastVisible = input.visible
        }

        result.tick = StreamingBenchmark.Percentiles(tickSamples)
        result.tickWork = meter.report
        result.step = StreamingBenchmark.Percentiles(stepSamples)
        result.tickGeneration = StreamingBenchmark.Percentiles(generationSamples)
        result.tickGenerationMicroseconds = generationSamples.reduce(0, +)
        let pregenerated = world.pregenerationStats
        result.tickGeneratedChunks = pregenerated.tickGeneratedChunks - filled.tickGeneratedChunks
        result.cacheHits = pregenerated.cacheHits - filled.cacheHits
        result.peakCachedChunks = pregenerated.peakCachedChunks
        result.workerGenerations = pregenerated.workerGenerations - filled.workerGenerations
        let resident = world.residentChunks
        result.finalResident = resident.count
        result.beyondKeepAtEnd = resident.filter {
            StreamedWorld.chunkGap($0, to: lastVisible) > StreamedWorld.priorityKeepGap
        }.count
        result.rssEndMiB = Int(SnapshotMetrics.peakMemoryMiB())

        var loads = [Double](repeating: 0, count: 3)
        if getloadavg(&loads, 3) == 3 { result.loadAverages = loads }
        return result
    }

    private static func record(_ stats: StreamedWorld.Stats, into result: inout Result) {
        result.peakGenerationChunks = max(result.peakGenerationChunks, stats.residentGenerationChunks)
        result.peakSimulationChunks = max(result.peakSimulationChunks, stats.residentSimulationChunks)
        result.peakResidentCells = max(result.peakResidentCells, stats.residentCells)
        result.peakResident = max(result.peakResident, stats.residentSimulationChunks)
    }
}

/// Runs `--streaming-priority` with pre-generation on, then off, prints every
/// line of each run and exits 1 when either fails. Peak RSS never decreases
/// within a process, so only the first run's memory growth is independent.
func runStreamingPriorityMode() throws {
    var passed = true
    for pregeneration in [true, false] {
        let result = try StreamingPriorityBenchmark.run(pregeneration: pregeneration)
        for line in result.lines {
            print(line)
        }
        passed = passed && result.failures.isEmpty
    }
    if !passed {
        exit(1)
    }
}
