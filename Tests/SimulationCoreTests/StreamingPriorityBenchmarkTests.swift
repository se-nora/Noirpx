import XCTest
@testable import SimBenchmark
import SimulationCore

/// The `--streaming-priority` driver: mode selection, camera wiring, output
/// keys, pass/fail rules (wall time and tick work), truncated runs and the
/// instruction counter. The full descent runs only in the slow tier
/// (`StreamedWorldPrioritySlowTests`).
final class StreamingPriorityBenchmarkTests: XCTestCase {
    private let reference = StreamingBenchmark.TickWork.referenceInstructionsPerCPUMicrosecond

    func testStreamingPriorityAloneSelectsMode() {
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--streaming-priority"]), .success(.streamingPriority))
        XCTAssertEqual(CommandLineMode.parse(arguments: ["--streaming-priority", "--streaming-priority"]),
                       .success(.streamingPriority))
    }

    func testStreamingPriorityCombinedWithAnyOtherFlagIsRejected() {
        for other in [["--digest"], ["--motion-10k"], ["--incremental"], ["--phased"], ["--streaming"],
                      ["--screenshots", "dir"]] {
            for arguments in [["--streaming-priority"] + other, other + ["--streaming-priority"]] {
                XCTAssertEqual(CommandLineMode.parse(arguments: arguments), .failure(.streamingPriorityNotExclusive),
                               "arguments \(arguments)")
            }
        }
    }

    func testCameraInputCoversKeepRectangle() throws {
        var camera = StreamingPriorityBenchmark.Camera()
        let focus = CellPosition(x: 4_000, y: -3_000)
        let input = try camera.input(focus)
        XCTAssertEqual(input.focus, focus)
        XCTAssertEqual(input.viewport.columns, 509)
        XCTAssertEqual(input.viewport.rows, 286)
        XCTAssertEqual(input.visible, input.viewport.visibleChunks)
        let gap = StreamedWorld.priorityKeepGap
        XCTAssertEqual(input.keep, ChunkRegion(x: (input.visible.x.lowerBound - gap)...(input.visible.x.upperBound + gap),
                                               y: (input.visible.y.lowerBound - gap)...(input.visible.y.upperBound + gap)))
        XCTAssertEqual(input.priorities.count, input.keep.chunkCount)
        XCTAssertTrue(input.keep.positions.allSatisfy { input.priorities[$0] != nil })
        for position in input.visible.positions {
            XCTAssertEqual(input.priorities[position], .critical, "visible \(position)")
        }
    }

    /// A result that passes every rule.
    private func passingResult() -> StreamingPriorityBenchmark.Result {
        var result = StreamingPriorityBenchmark.Result()
        result.workers = 2
        result.viewColumns = 509
        result.viewRows = 286
        result.fillChunks = 238
        result.totalTicks = 4_096
        result.tick.p95 = 4_000
        result.tickWork = scriptedTickWork(instructionsPerTick: Array(repeating: 1_000 * reference, count: 4_096))
        result.trackerRegionMax = 304
        result.peakResident = 304
        result.firstTenthPeakResident = 304
        result.finalResident = 304 + StreamingPriorityBenchmark.residentSlack
        result.installs = 1_200
        result.evictions = 1_100
        result.peakGenerationChunks = 9
        result.peakSimulationChunks = 304
        result.peakResidentCells = 304 * 4_096
        result.peakActingCells = StreamedWorld.maxActingCellsInSimulatedRegion
        result.creatures.peakLive = 12
        result.creatures.ticksWithCreatures = 4_000
        result.rssAfterFillMiB = 50
        result.rssEndMiB = 50 + StreamingBenchmark.memoryGrowthLimitMiB
        return result
    }

    func testResultLinesCarryEveryRequiredKey() {
        let lines = passingResult().lines
        let prefixes = [
            "STREAMING_PRIORITY_WORLD SEED=5717ea3d00000001 VIEW=509x286 CAMERA_SPEED=8 INSTALL_CAP=8 " +
                "LOAD_GAP=4 KEEP_GAP=5 SIMULATED_RADIUS=4 WORKERS=2 PREGEN=ON",
            "STREAMING_PRIORITY_FILL CHUNKS=238 MS=",
            "STREAMING_PRIORITY_TICKS TOTAL=4096 P50_TICK_US=",
            "STREAMING_PRIORITY_TICK_WORK P50_INSTRUCTIONS=",
            "STREAMING_PRIORITY_GENERATION PREGEN=ON TICK_GEN_CHUNKS=0 TICK_GEN_TOTAL_US=0 " +
                "TICK_GEN_P99_TICK_US=0 TICK_GEN_MAX_TICK_US=0 CACHE_HITS=0 HIT_RATE_PCT=0.0 CACHE_PEAK=0/64 " +
                "WORKER_GENERATIONS=0",
            "STREAMING_PRIORITY_STEP P50_US=",
            "STREAMING_PRIORITY_RESIDENCY PEAK=304 FIRST10PCT_PEAK=304 FINAL=338 SLACK=34 INSTALLS=1200 " +
                "EVICTIONS=1100 STORED=0",
            "STREAMING_PRIORITY_PEAKS GEN_CHUNKS=9/16 SIM_CHUNKS=304/1024 RESIDENT_CELLS=1245184/4194304 " +
                "ACTING_CELLS=\(StreamedWorld.maxActingCellsInSimulatedRegion)/\(StreamedWorld.maxActingCellsInSimulatedRegion)",
            "STREAMING_PRIORITY_CREATURES PEAK_LIVE=12/162 TICKS_WITH_CREATURES=4000 KILLED=0",
            "STREAMING_PRIORITY_VISIBILITY MISSING_VISIBLE_TICKS=0 MISSING_SIMULATED_TICKS=0 BEYOND_KEEP_AT_END=0",
            "STREAMING_PRIORITY_MEMORY RSS_AFTER_FILL_MIB=50 RSS_END_MIB=178 GROWTH_MIB=128 LIMIT_MIB=128",
            "STREAMING_PRIORITY_LOAD LOADAVG_1M=",
            "STREAMING_PRIORITY_RESULT PASS",
        ]
        XCTAssertEqual(lines.count, 13)
        XCTAssertEqual(lines.count, prefixes.count)
        for (line, prefix) in zip(lines, prefixes) {
            XCTAssertTrue(line.hasPrefix(prefix), "\(line) does not start with \(prefix)")
        }
        let text = lines.joined(separator: "\n")
        for key in ["P95_TICK_US=", "P99_TICK_US=", "MAX_TICK_US=", " P95_US=", " MAX_US=", "TRACKER_REGION_MAX=304",
                    "LOADAVG_5M=", "LOADAVG_15M=", " P95_REFERENCE_US=1000 ", " BOUND=ASSERTED COUNTER=OK"] {
            XCTAssertTrue(text.contains(key), "missing \(key)")
        }
        XCTAssertEqual(lines.last, "STREAMING_PRIORITY_RESULT PASS")
    }

    func testGenerationLineReportsPregenerationAndHitRate() {
        var result = passingResult()
        result.pregeneration = false
        result.tickGeneratedChunks = 1
        result.tickGenerationMicroseconds = 75
        result.tickGeneration.p99 = 60
        result.tickGeneration.max = 75
        result.cacheHits = 2
        result.peakCachedChunks = 37
        result.workerGenerations = 40
        XCTAssertTrue(result.lines[0].hasSuffix(" PREGEN=OFF"), result.lines[0])
        XCTAssertEqual(result.lines[4],
                       "STREAMING_PRIORITY_GENERATION PREGEN=OFF TICK_GEN_CHUNKS=1 TICK_GEN_TOTAL_US=75 " +
                           "TICK_GEN_P99_TICK_US=60 TICK_GEN_MAX_TICK_US=75 CACHE_HITS=2 HIT_RATE_PCT=66.7 " +
                           "CACHE_PEAK=37/64 WORKER_GENERATIONS=40")
    }

    func testResultFailsOnEachRule() {
        XCTAssertEqual(passingResult().failures, [])
        let cases: [(String, (inout StreamingPriorityBenchmark.Result) -> Void)] = [
            ("P95", {
                $0.tickWork = scriptedTickWork(instructionsPerTick: Array(
                    repeating: StreamingBenchmark.TickWork.boundInstructions + 1, count: 4_096))
            }),
            ("INSTRUCTIONS_UNAVAILABLE", { $0.tickWork = StreamingBenchmark.TickWork() }),
            ("CEILING", { $0.peakGenerationChunks = StreamedWorld.maxResidentGenerationChunks + 1 }),
            ("CEILING", { $0.peakSimulationChunks = StreamedWorld.maxResidentSimulationChunks + 1 }),
            ("CEILING", { $0.peakResidentCells = StreamedWorld.maxResidentCells + 1 }),
            ("ACTING_CEILING", { $0.peakActingCells = StreamedWorld.maxActingCellsInSimulatedRegion + 1 }),
            ("NO_CREATURES", { $0.creatures.peakLive = 0 }),
            ("CREATURE_CEILING", { $0.creatures.peakLive = StreamedCreatures.maxLiveCreatures + 1 }),
            ("MEMORY", { $0.rssEndMiB = $0.rssAfterFillMiB + StreamingBenchmark.memoryGrowthLimitMiB + 1 }),
            ("VISIBLE_MISSING", { $0.missingVisibleTicks = 1 }),
            ("SIMULATED_MISSING", { $0.missingSimulatedTicks = 1 }),
            ("BEYOND_KEEP", { $0.beyondKeepAtEnd = 1 }),
            ("RESIDENT_GROWTH", { $0.finalResident = $0.firstTenthPeakResident + StreamingPriorityBenchmark.residentSlack + 1 }),
        ]
        for (reason, mutate) in cases {
            var result = passingResult()
            mutate(&result)
            XCTAssertEqual(result.failures, [reason])
            XCTAssertEqual(result.lines.last, "STREAMING_PRIORITY_RESULT FAIL REASONS=\(reason)")
        }
        var several = passingResult()
        several.beyondKeepAtEnd = 2
        several.tickWork = scriptedTickWork(instructionsPerTick: Array(
            repeating: StreamingBenchmark.TickWork.boundInstructions + 1, count: 4_096))
        several.missingVisibleTicks = 3
        XCTAssertEqual(several.lines.last, "STREAMING_PRIORITY_RESULT FAIL REASONS=P95,VISIBLE_MISSING,BEYOND_KEEP")
    }

    /// Unloaded-shaped tick work: mostly 500 reference µs, every 50th tick 2,000.
    private func unloadedInstructions() -> [UInt64] {
        (0..<4_096).map { $0 % 50 == 0 ? 2_000 * reference : 500 * reference }
    }

    /// Wall time inflated by load (p95 58,324 µs, triple the CPU time per
    /// tick) with the work unchanged passes.
    func testLoadShapedWallInflationPasses() {
        var result = passingResult()
        result.tick = StreamingBenchmark.Percentiles((0..<4_096).map { $0 < 410 ? 58_324 : 1_704 })
        result.tickWork = scriptedTickWork(instructionsPerTick: unloadedInstructions(), cpuNanosecondsPerTick: 3_000_000)
        XCTAssertGreaterThan(result.tick.p95, StreamingBenchmark.tickBudgetMicroseconds)
        XCTAssertEqual(result.failures, [])
        XCTAssertTrue(result.lines.contains { $0.hasPrefix("STREAMING_PRIORITY_TICKS ") && $0.contains(" P95_TICK_US=58324 ") },
                      result.lines.joined(separator: "\n"))
        XCTAssertEqual(result.lines.last, "STREAMING_PRIORITY_RESULT PASS")
    }

    /// 10 ms of reference work added to every tick fails `P95`.
    func testTenMillisecondTickRegressionFails() {
        var result = passingResult()
        result.tickWork = scriptedTickWork(instructionsPerTick: unloadedInstructions().map { $0 + 10_000 * reference })
        XCTAssertEqual(result.failures, ["P95"])
        XCTAssertGreaterThanOrEqual(result.tickWork.p95ReferenceMicroseconds, 10_000)
        XCTAssertEqual(result.lines.last, "STREAMING_PRIORITY_RESULT FAIL REASONS=P95")
    }

    func testTruncatedRunHasNoResidencyFailures() throws {
        let result = try StreamingPriorityBenchmark.run(tickLimit: 400)
        let timingDependent: Set<String> = ["P95", "MEMORY", "RESIDENT_GROWTH"]
        XCTAssertEqual(result.failures.filter { !timingDependent.contains($0) }, [], result.lines.joined(separator: "\n"))
        XCTAssertTrue(result.lines.contains { $0.hasPrefix("STREAMING_PRIORITY_TICKS TOTAL=400 ") })
        XCTAssertEqual(result.tickWork.counter, .measured, result.lines.joined(separator: "\n"))
        XCTAssertGreaterThan(result.tickWork.instructions.p50, 0)
        XCTAssertEqual(result.totalTicks, 400)
        XCTAssertEqual(result.workers, StreamingBenchmark.workerCount)
        XCTAssertGreaterThan(result.installs, 0)
        XCTAssertGreaterThan(result.evictions, 0)
        XCTAssertEqual(result.viewColumns, 509)
        XCTAssertEqual(result.viewRows, 286)
        XCTAssertGreaterThan(result.creatures.peakLive, 0, "the creature step runs inside the timed tick")
        // Nothing is stored on this path, so every install was generated on
        // the tick or taken from the cache, however the workers were timed.
        XCTAssertTrue(result.pregeneration)
        XCTAssertEqual(result.stored, 0)
        XCTAssertEqual(result.cacheHits + result.tickGeneratedChunks, result.installs)
    }

    func testTruncatedRunWithoutPregenerationGeneratesEveryInstallOnTheTick() throws {
        let result = try StreamingPriorityBenchmark.run(tickLimit: 400, pregeneration: false)
        XCTAssertFalse(result.pregeneration)
        XCTAssertGreaterThan(result.installs, 0)
        XCTAssertEqual(result.stored, 0)
        XCTAssertEqual(result.tickGeneratedChunks, result.installs)
        XCTAssertEqual(result.cacheHits, 0)
        XCTAssertEqual(result.peakCachedChunks, 0)
        XCTAssertEqual(result.workerGenerations, 0)
        XCTAssertGreaterThan(result.tickGenerationMicroseconds, 0)
    }

    /// The same 100 ticks retire nearly the same instructions twice: p50 and
    /// p95 agree within 10 %. A discarded first run takes the process's
    /// one-time costs (first-touch page faults, lazy set-up), which count as
    /// instructions and land only in the first run of a fresh test process.
    func testInstructionCountsRepeatAcrossRuns() throws {
        _ = try StreamingPriorityBenchmark.run(tickLimit: 100, workers: 1, pregeneration: false)
        let first = try StreamingPriorityBenchmark.run(tickLimit: 100, workers: 1, pregeneration: false)
        let second = try StreamingPriorityBenchmark.run(tickLimit: 100, workers: 1, pregeneration: false)
        let message = [first, second].map { $0.tickWork.line(prefix: "STREAMING_PRIORITY_TICK_WORK") }
            .joined(separator: "\n")
        XCTAssertEqual(first.tickWork.counter, .measured, message)
        XCTAssertEqual(second.tickWork.counter, .measured, message)
        for (a, b) in [(first.tickWork.instructions.p50, second.tickWork.instructions.p50),
                       (first.tickWork.instructions.p95, second.tickWork.instructions.p95)] {
            XCTAssertLessThanOrEqual((max(a, b) - min(a, b)) * 10, max(a, b), message)
        }
    }

    /// Worker instructions are credited to the tick they run in: a second
    /// worker changes the total outside the tick windows by at most 3 % and
    /// loses at most 3 % of the work inside them. The windows may grow by up
    /// to 6 %; the likely cause of that growth is the cost of dispatching the
    /// workers, which may rise with the acting cells and the machine's load. A
    /// discarded first run takes the process's one-time costs, as in the repeat
    /// test above.
    func testWorkerInstructionsAreCreditedInsideTheirTick() throws {
        _ = try StreamingPriorityBenchmark.run(tickLimit: 100, workers: 1, pregeneration: false)
        let one = try StreamingPriorityBenchmark.run(tickLimit: 100, workers: 1, pregeneration: false).tickWork
        let two = try StreamingPriorityBenchmark.run(tickLimit: 100, workers: 2, pregeneration: false).tickWork
        let window1 = one.totalInstructions
        let window2 = two.totalInstructions
        let outside1 = one.spanInstructions - one.totalInstructions
        let outside2 = two.spanInstructions - two.totalInstructions
        let message = "WINDOW1=\(window1) WINDOW2=\(window2) OUTSIDE1=\(outside1) OUTSIDE2=\(outside2)"
        XCTAssertEqual(one.counter, .measured, message)
        XCTAssertEqual(two.counter, .measured, message)
        XCTAssertLessThanOrEqual((max(outside1, outside2) - min(outside1, outside2)) * 100, 3 * outside1, message)
        XCTAssertGreaterThanOrEqual(window2 * 100, 97 * window1, message)
        XCTAssertLessThanOrEqual(window2 * 100, 106 * window1, message)
    }
}
