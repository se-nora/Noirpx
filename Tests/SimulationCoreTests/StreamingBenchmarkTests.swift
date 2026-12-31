import XCTest
@testable import SimBenchmark
import SimulationCore

/// Tick work from a `TickWorkMeter` fed scripted cumulative counters: tick `i`
/// retires `instructionsPerTick[i]` and uses `cpuNanosecondsPerTick`, and each
/// gap between ticks retires 1,000 instructions outside the windows.
func scriptedTickWork(instructionsPerTick: [UInt64], cpuNanosecondsPerTick: UInt64 = 1_000_000,
                      assertsBound: Bool = true) -> StreamingBenchmark.TickWork {
    var reads: [StreamingBenchmark.ProcessWorkCounters] = []
    var counters = StreamingBenchmark.ProcessWorkCounters(instructions: 5_000, cpuNanoseconds: 2_000)
    for instructions in instructionsPerTick {
        reads.append(counters)
        counters.instructions += instructions
        counters.cpuNanoseconds += cpuNanosecondsPerTick
        reads.append(counters)
        counters.instructions += 1_000
    }
    var next = 0
    var meter = StreamingBenchmark.TickWorkMeter(capacity: instructionsPerTick.count) {
        defer { next += 1 }
        return reads[next]
    }
    for _ in instructionsPerTick {
        meter.begin()
        meter.end()
    }
    var work = meter.report
    work.assertsBound = assertsBound
    return work
}

/// The `--streaming` driver's path, output keys and pass/fail rules. The run
/// itself (wall time and tick work) is exercised only in the slow tier.
final class StreamingBenchmarkTests: XCTestCase {
    private let reference = StreamingBenchmark.TickWork.referenceInstructionsPerCPUMicrosecond
    private let path = StreamingBenchmark.path(generator: StreamedWorldGenerator(seed: StreamingBenchmark.seed))

    func testPathRespectsMaxStepAndWorldBounds() {
        let cells = StreamedWorld.worldCells
        var previous = path.start
        for (index, focus) in path.steps.enumerated() {
            XCTAssertLessThanOrEqual(abs(focus.x - previous.x), StreamedWorld.maxFocusStepPerTick, "step \(index)")
            XCTAssertLessThanOrEqual(abs(focus.y - previous.y), StreamedWorld.maxFocusStepPerTick, "step \(index)")
            XCTAssertTrue((cells.minX...cells.maxX).contains(focus.x), "step \(index)")
            XCTAssertTrue((cells.minY...cells.maxY).contains(focus.y), "step \(index)")
            previous = focus
        }
    }

    func testPathCoversFullHeightThenFullWidth() {
        let cells = StreamedWorld.worldCells
        XCTAssertEqual(path.start.y, cells.maxY)
        XCTAssertEqual(path.descentTicks, 4_096)
        XCTAssertEqual(path.steps[path.descentTicks - 1].y, cells.minY, "the descent reaches the bottom row")
        XCTAssertTrue(path.steps[0..<path.descentTicks].allSatisfy { $0.y < cells.maxY })
        XCTAssertEqual(path.steps[path.traverseStartIndex - 1], CellPosition(x: cells.minX, y: StreamingBenchmark.traverseY))
        XCTAssertEqual(path.traverseTicks, 2_048)
        XCTAssertEqual(path.steps.last, CellPosition(x: cells.maxX, y: StreamingBenchmark.traverseY))
        XCTAssertTrue(path.steps[path.traverseStartIndex...].allSatisfy { $0.y == StreamingBenchmark.traverseY })
        // The descent follows the corridor whenever the step allows it.
        let generator = StreamedWorldGenerator(seed: StreamingBenchmark.seed)
        let onCorridor = path.steps[0..<path.descentTicks].filter { generator.corridorCenterX(atY: $0.y) == $0.x }
        XCTAssertGreaterThan(onCorridor.count, path.descentTicks * 9 / 10)
    }

    /// One capture per band on the descent, then e and d on the traverse.
    /// Each band's window lies inside its nominal depth, clear of the 267-row
    /// view's half height at both ends, and the descent passes through it.
    func testCaptureLabelsAndBandWindows() throws {
        XCTAssertEqual(StreamingBenchmark.captureLabels,
                       ["band0", "band1", "band2", "band3", "band4", "band5", "band6", "band7", "e", "d"])
        XCTAssertGreaterThan(StreamingBenchmark.bandCaptureInset, try StreamingBenchmark.viewport(
            at: CellPosition(x: 8_192, y: -16_000)).rows / 2)
        let descentDepths = path.steps[0..<path.descentTicks].map { -1 - $0.y }
        for band in 0..<StreamedWorldGenerator.bandCount {
            let window = StreamingBenchmark.bandCaptureDepths(band: band)
            let nominal = StreamedWorldGenerator.nominalDepths(band: band)
            XCTAssertEqual(window.lowerBound - nominal.lowerBound, 288, "band \(band)")
            XCTAssertEqual(nominal.upperBound - window.upperBound, 288, "band \(band)")
            XCTAssertTrue(descentDepths.contains(where: window.contains), "the descent enters band \(band)'s window")
        }
    }

    /// A result that passes every rule.
    private func passingResult() -> StreamingBenchmark.Result {
        var result = StreamingBenchmark.Result()
        result.workers = 2
        result.fillChunks = 91
        result.totalTicks = path.steps.count
        result.descentTicks = path.descentTicks
        result.traverseTicks = path.traverseTicks
        result.tick.p95 = 4_000
        result.tickWork = scriptedTickWork(instructionsPerTick: Array(repeating: 1_000 * reference, count: 7_000))
        result.generation.p95 = 200
        result.peakGenerationChunks = 9
        result.peakSimulationChunks = 289
        result.peakAllocatedChunks = 250
        result.peakResidentCells = 289 * 4_096
        result.peakActingCells = StreamedWorld.maxActingCellsInSimulatedRegion
        result.creatures.peakLive = 12
        result.creatures.ticksWithCreatures = 6_000
        result.rssAfterFillMiB = 50
        result.rssEndMiB = 70
        result.screenshotsRequested = true
        result.captures = StreamingBenchmark.captureLabels.map {
            StreamingBenchmark.Capture(label: $0, center: CellPosition(x: 8_192, y: -32_256), materials: 3,
                                       crosses512: "xy", path: "/tmp/\($0).png")
        }
        result.growth = StreamingGrowth.Report(
            bands: (0..<StreamedWorldGenerator.bandCount).map {
                StreamingGrowth.Band(band: $0, sampleTicks: 100, generatedPeak: 60, livePeak: 60)
            },
            peak: StreamingGrowth.Peak(tick: 7, focus: CellPosition(x: 8_192, y: -100), band: 0,
                                       depths: 0...575, live: 60, generated: 60))
        result.dwell = (0..<StreamedWorldGenerator.bandCount).map {
            StreamingGrowth.Dwell(band: $0, focus: CellPosition(x: 9_214, y: -100 - 4_096 * $0), inBand: true,
                                  dwellTicks: 3_600, generated: 10, livePeak: 10, liveEnd: 10, peakTick: 0)
        }
        return result
    }

    func testResultLinesCarryEveryRequiredKey() {
        let text = passingResult().lines.joined(separator: "\n")
        let keys = [
            "STREAMING_WORLD WIDTH=16384 HEIGHT=32768 SIM_CHUNK_SLOTS=131072 SEED=", "CAMERA_SPEED=8",
            "INSTALL_CAP=4", "WANTED_RADIUS=6", "KEEP_RADIUS=8", "SIMULATED_RADIUS=4 WORKERS=2",
            "STREAMING_FILL CHUNKS=", " MS=",
            "STREAMING_TICKS TOTAL=", "DESCENT=4096", "TRAVERSE=2048", "P50_TICK_US=", "P95_TICK_US=",
            "P99_TICK_US=", "MAX_TICK_US=",
            "STREAMING_TICK_WORK P50_INSTRUCTIONS=\(1_000 * reference) P95_INSTRUCTIONS=\(1_000 * reference) " +
                "MAX_INSTRUCTIONS=\(1_000 * reference) P95_REFERENCE_US=1000 BUDGET_US=8000 " +
                "BOUND_INSTRUCTIONS=\(8_000 * reference) REFERENCE_INSTRUCTIONS_PER_CPU_US=\(reference) " +
                "MEASURED_INSTRUCTIONS_PER_CPU_US=", "WINDOW_INSTRUCTIONS=\(7_000_000 * reference) ",
            "SPAN_INSTRUCTIONS=\(7_000_000 * reference + 6_999_000) BOUND=ASSERTED COUNTER=OK",
            "STREAMING_DESCENT FIRST10PCT_P95_TICK_US=", "LAST10PCT_P95_TICK_US=",
            "STREAMING_PUBLISH_PROXY P50_US=", "P95_US=",
            "STREAMING_GENERATION CHUNKS=", "MAX_US=",
            "STREAMING_PEAKS GEN_CHUNKS=9/16", "SIM_CHUNKS=289/1024", "ALLOCATED_CHUNKS=250/1024",
            "RESIDENT_CELLS=1183744/4194304", "ACTING_CELLS=", "ACTING_CELLS_P95=",
            "STREAMING_CREATURES PEAK_LIVE=12/162 TICKS_WITH_CREATURES=6000 KILLED=0",
            "STREAMING_MEMORY RSS_AFTER_FILL_MIB=50 RSS_END_MIB=70 GROWTH_MIB=20 LIMIT_MIB=128",
            "STREAMING_LOAD LOADAVG_1M=", "LOADAVG_5M=", "LOADAVG_15M=",
            "STREAMING_SCREENSHOT LABEL=band0 CENTER=8192,-32256 DEPTH=32255 MATERIALS=3 CROSSES_512=xy " +
                "PATH=/tmp/band0.png",
            "STREAMING_GROWTH BAND=", "SAMPLE_TICKS=", "GENERATED_PEAK=", "LIVE_PEAK=", "RATIO=", "FACTOR=",
            "STREAMING_GROWTH_PEAK TICK=", "FOCUS=", "BAND=", "DEPTHS=", "LIVE=", "GENERATED=",
            "STREAMING_DWELL BAND=0 FOCUS=9214,-100 DWELL_TICKS=3600 GENERATED=10 LIVE_PEAK=10 LIVE_END=10 " +
                "PEAK_TICK=0 RATIO=1.000 FACTOR=1",
            "STREAMING_RESULT PASS",
        ]
        for key in keys {
            XCTAssertTrue(text.contains(key), "missing \(key)")
        }
        XCTAssertEqual(text.components(separatedBy: "STREAMING_SCREENSHOT").count - 1,
                       StreamedWorldGenerator.bandCount + 2)
        let lines = passingResult().lines
        let growthLines = lines.filter { $0.hasPrefix("STREAMING_GROWTH") }
        let dwellLines = lines.filter { $0.hasPrefix("STREAMING_DWELL") }
        XCTAssertEqual(growthLines.count, StreamedWorldGenerator.bandCount + 1)
        XCTAssertEqual(dwellLines.count, StreamedWorldGenerator.bandCount)
        XCTAssertEqual(Array(lines.suffix(growthLines.count + dwellLines.count + 1)),
                       growthLines + dwellLines + ["STREAMING_RESULT PASS"],
                       "the growth lines, then the dwell lines, then STREAMING_RESULT last")
    }

    func testResultFailsWhenGrowthIsUnmeasured() {
        var result = passingResult()
        result.growth.bands[3] = StreamingGrowth.Band(band: 3)
        XCTAssertEqual(result.failures, ["GROWTH_UNMEASURED"])
        XCTAssertEqual(result.lines.last, "STREAMING_RESULT FAIL REASONS=GROWTH_UNMEASURED")
        XCTAssertEqual(StreamingBenchmark.Result().growth, StreamingGrowth.Report(), "an unset report is incomplete")
        XCTAssertFalse(StreamingBenchmark.Result().growth.isComplete)
    }

    func testResultFailsOnCeilingP95ActingOrMemory() {
        XCTAssertEqual(passingResult().failures, [])
        let cases: [(String, (inout StreamingBenchmark.Result) -> Void)] = [
            ("P95", { result in
                result.tickWork = scriptedTickWork(instructionsPerTick: Array(
                    repeating: StreamingBenchmark.TickWork.boundInstructions + 1, count: 7_000))
            }),
            ("INSTRUCTIONS_UNAVAILABLE", { $0.tickWork = StreamingBenchmark.TickWork() }),
            ("GENERATION_P95", { $0.generation.p95 = 501 }),
            ("CEILING", { $0.peakGenerationChunks = 17 }),
            ("CEILING", { $0.peakSimulationChunks = 1_025 }),
            ("CEILING", { $0.peakAllocatedChunks = 1_025 }),
            ("CEILING", { $0.peakResidentCells = 4_194_305 }),
            ("ACTING_CEILING", { $0.peakActingCells = StreamedWorld.maxActingCellsInSimulatedRegion + 1 }),
            ("NO_CREATURES", { $0.creatures.peakLive = 0 }),
            ("CREATURE_CEILING", { $0.creatures.peakLive = StreamedCreatures.maxLiveCreatures + 1 }),
            ("MEMORY", { $0.rssEndMiB = $0.rssAfterFillMiB + 129 }),
            ("SCREENSHOT_MISSING", { $0.captures.removeLast() }),
            ("SCREENSHOT_MISSING", { result in
                result.captures = result.captures.map {
                    StreamingBenchmark.Capture(label: $0.label, center: $0.center, materials: $0.materials,
                                               crosses512: $0.crosses512, path: nil)
                }
            }),
            ("MATERIAL_VARIETY", { result in
                result.captures = result.captures.map {
                    StreamingBenchmark.Capture(label: $0.label, center: $0.center, materials: 2,
                                               crosses512: $0.crosses512, path: $0.path)
                }
            }),
            ("DWELL_UNMEASURED", { $0.dwell[5].generated = 0 }),
            ("DWELL_ACTING_CEILING", { $0.dwell[1].livePeak = StreamedWorld.maxActingCellsInSimulatedRegion + 1 }),
        ]
        for (reason, mutate) in cases {
            var result = passingResult()
            mutate(&result)
            XCTAssertEqual(result.failures, [reason])
            XCTAssertEqual(result.lines.last, "STREAMING_RESULT FAIL REASONS=\(reason)")
        }
        var unwritten = passingResult()
        unwritten.screenshotsRequested = false
        unwritten.captures = unwritten.captures.map {
            StreamingBenchmark.Capture(label: $0.label, center: $0.center, materials: $0.materials,
                                       crosses512: $0.crosses512, path: nil)
        }
        XCTAssertEqual(unwritten.failures, [], "without a directory no PNG is expected")
    }

    /// Unloaded-shaped tick work: mostly 500 reference µs, every 50th tick 2,000.
    private func unloadedInstructions(count: Int) -> [UInt64] {
        (0..<count).map { $0 % 50 == 0 ? 2_000 * reference : 500 * reference }
    }

    /// The failing gate's shape: the first 410 ticks at 58,324 µs wall and
    /// the rest at 1,704 µs, triple the CPU time per tick, the same work.
    func testLoadShapedWallInflationPasses() {
        var result = passingResult()
        let ticks = path.steps.count
        result.tick = StreamingBenchmark.Percentiles((0..<ticks).map { $0 < 410 ? 58_324 : 1_704 })
        result.descentFirst10P95 = 58_324
        result.descentLast10P95 = 1_704
        result.tickWork = scriptedTickWork(instructionsPerTick: unloadedInstructions(count: ticks),
                                           cpuNanosecondsPerTick: 3_000_000)
        XCTAssertGreaterThan(result.tick.p95, StreamingBenchmark.tickBudgetMicroseconds)
        XCTAssertEqual(result.failures, [])
        let lines = result.lines
        XCTAssertTrue(lines.contains { $0.hasPrefix("STREAMING_TICKS ") && $0.contains(" P95_TICK_US=58324 ") },
                      lines.joined(separator: "\n"))
        XCTAssertEqual(lines.last, "STREAMING_RESULT PASS")
    }

    /// 10 ms of reference work added to every tick fails `P95`.
    func testTenMillisecondTickRegressionFails() {
        var result = passingResult()
        result.tickWork = scriptedTickWork(
            instructionsPerTick: unloadedInstructions(count: path.steps.count).map { $0 + 10_000 * reference })
        XCTAssertEqual(result.failures, ["P95"])
        XCTAssertGreaterThanOrEqual(result.tickWork.p95ReferenceMicroseconds, 10_000)
        XCTAssertEqual(result.lines.last, "STREAMING_RESULT FAIL REASONS=P95")
    }

    func testUnavailableCounterFailsExplicitly() {
        struct ReadFailure: Error, CustomStringConvertible {
            var description: String { "scripted read failure" }
        }
        func meter(reads: [StreamingBenchmark.ProcessWorkCounters?], ticks: Int) -> StreamingBenchmark.TickWork {
            var next = 0
            var meter = StreamingBenchmark.TickWorkMeter {
                defer { next += 1 }
                guard let counters = reads[next] else { throw ReadFailure() }
                return counters
            }
            for _ in 0..<ticks {
                meter.begin()
                meter.end()
            }
            return meter.report
        }
        func counters(_ instructions: UInt64, _ cpu: UInt64) -> StreamingBenchmark.ProcessWorkCounters {
            StreamingBenchmark.ProcessWorkCounters(instructions: instructions, cpuNanoseconds: cpu)
        }
        let cases: [(String, StreamingBenchmark.TickWork)] = [
            ("throwing reader", meter(reads: [counters(10, 10), nil], ticks: 3)),
            ("zero reader", meter(reads: Array(repeating: counters(0, 0), count: 6), ticks: 3)),
            ("backwards counter", meter(reads: [counters(10, 10), counters(20, 20), counters(15, 30)], ticks: 2)),
            ("no tick", meter(reads: [], ticks: 0)),
            ("default", StreamingBenchmark.TickWork()),
        ]
        for (name, work) in cases {
            XCTAssertEqual(work.failures, ["INSTRUCTIONS_UNAVAILABLE"], name)
            let line = work.line(prefix: "STREAMING_TICK_WORK")
            XCTAssertTrue(line.contains(" COUNTER=UNAVAILABLE REASON="), "\(name): \(line)")
            var result = passingResult()
            result.tickWork = work
            XCTAssertEqual(result.failures, ["INSTRUCTIONS_UNAVAILABLE"], name)
        }
        XCTAssertTrue(cases[0].1.line(prefix: "X").hasSuffix("REASON=scripted read failure"))
        XCTAssertTrue(cases[1].1.line(prefix: "X").contains("0 instructions retired"))
    }

    func testDebugBuildSkipsBoundWithPrintedReason() {
        #if DEBUG
        XCTAssertFalse(StreamingBenchmark.TickWork.assertsBoundInThisBuild)
        #else
        XCTAssertTrue(StreamingBenchmark.TickWork.assertsBoundInThisBuild)
        #endif
        XCTAssertEqual(StreamingBenchmark.TickWork().assertsBound, StreamingBenchmark.TickWork.assertsBoundInThisBuild)
        let above = scriptedTickWork(instructionsPerTick: Array(
            repeating: StreamingBenchmark.TickWork.boundInstructions + 1, count: 100), assertsBound: false)
        XCTAssertEqual(above.failures, [])
        XCTAssertTrue(above.line(prefix: "STREAMING_TICK_WORK").contains(" BOUND=SKIPPED_DEBUG COUNTER=OK"))
        var unavailable = StreamingBenchmark.TickWork()
        unavailable.assertsBound = false
        XCTAssertEqual(unavailable.failures, ["INSTRUCTIONS_UNAVAILABLE"], "an unusable counter fails in debug too")
    }

    func testCreatureLoadCountsLivePeakTicksAndDistinctKills() {
        var load = StreamingBenchmark.CreatureLoad()
        let first = Creature(id: 1, kind: .crawler, position: CellPosition(x: 0, y: -100))
        let second = Creature(id: 2, kind: .crawler, position: CellPosition(x: 20, y: -100))
        var dead = second
        dead.state = .dead
        load.sample([])
        load.sample([first, second])
        load.sample([first, dead])
        load.sample([first, dead])
        XCTAssertEqual(load.peakLive, 2)
        XCTAssertEqual(load.ticksWithCreatures, 3)
        XCTAssertEqual(load.killedIds, [2], "a dead creature listed over several ticks counts once")
        XCTAssertEqual(load.line(prefix: "STREAMING_CREATURES"),
                       "STREAMING_CREATURES PEAK_LIVE=2/162 TICKS_WITH_CREATURES=3 KILLED=1")
        XCTAssertEqual(load.failures, [])
        XCTAssertEqual(StreamingBenchmark.CreatureLoad().failures, ["NO_CREATURES"])
    }

    func testCrossingsAndVisibleMaterials() throws {
        let corner = try StreamingBenchmark.viewport(at: CellPosition(x: 8_192, y: -32_256))
        XCTAssertEqual(StreamingBenchmark.crossings(corner.visibleCellRange), "xy")
        let inside = try StreamingBenchmark.viewport(at: CellPosition(x: 8_192 + 256, y: -32_256 + 256))
        XCTAssertEqual(StreamingBenchmark.crossings(inside.visibleCellRange), "none")
        XCTAssertEqual(corner.columns, 427)
        XCTAssertEqual(corner.rows, 267)
    }

    func testDwellIsAtLeastTheMinimum() {
        XCTAssertEqual(StreamingBenchmark.minimumDwellTicks, 3_600)
        XCTAssertGreaterThanOrEqual(StreamingBenchmark.dwellTicks, StreamingBenchmark.minimumDwellTicks)
    }

    func testDwellCandidatesAreDisjointFullRegionsInsideTheBand() throws {
        let generator = StreamedWorldGenerator(seed: StreamingBenchmark.seed)
        let shifts = [0, -1, 1, -2, 2, -3, 3, -4, 4, -5, 5, -6, 6, -7, 7, -8, 8, -9, 9, -10, 10, -11, 11, -12, 12,
                      -13, -14, -15]
        let radius = StreamedWorld.simulatedRadius
        for band in 0..<StreamedWorldGenerator.bandCount {
            let candidates = try StreamingBenchmark.dwellCandidates(band: band, generator: generator)
            XCTAssertEqual(candidates.count, 28, "band \(band)")
            XCTAssertEqual(candidates.first, try StreamedRun.startPosition(.gallery(band: band), generator: generator))
            XCTAssertEqual(candidates.map(\.x), shifts.map { StreamedRun.galleryStartX + 576 * $0 }, "band \(band)")
            var columns = Set<Int>()
            for candidate in candidates {
                let centerX = candidate.x + FixtureCharacter.width / 2
                XCTAssertEqual(candidate.y, generator.galleryCenterY(band: band, atX: centerX) - 8)
                let window = StreamedWorld.chunkWindow(around: candidate, radius: radius)
                let center = ChunkPosition(cell: candidate)
                XCTAssertEqual(window, ChunkRegion(x: (center.x - radius)...(center.x + radius),
                                                   y: (center.y - radius)...(center.y + radius)),
                               "band \(band) candidate \(candidate) is clamped")
                XCTAssertEqual(StreamingGrowth.band(of: window), band, "band \(band) candidate \(candidate)")
                XCTAssertTrue(StreamingGrowth.dwellRegionIsInBand(window, band: band))
                XCTAssertTrue(columns.isDisjoint(with: window.x), "band \(band) candidate \(candidate) overlaps")
                columns.formUnion(window.x)
            }
        }
    }

    func testDwellFocusIsTheFirstCandidateWithTheMostGeneratedCells() {
        let candidates = (0..<5).map { CellPosition(x: 1_000 * $0, y: -100) }
        let counts = [3, 7, 2, 7, 5]
        XCTAssertEqual(StreamingBenchmark.selectDwellFocus(candidates) { counts[$0.x / 1_000] }, candidates[1],
                       "the greatest count wins, ties to the earlier candidate")
        XCTAssertEqual(StreamingBenchmark.selectDwellFocus(candidates) { $0.x == 4_000 ? 1 : 0 }, candidates[4])
        XCTAssertEqual(StreamingBenchmark.selectDwellFocus(candidates) { _ in 0 }, candidates[0],
                       "no generated cell anywhere selects the gallery start")
    }

    func testDwellDoesNotDependOnWorkerCountAndAShortDwellIsUnmeasured() throws {
        let one = try StreamingBenchmark.dwell(band: 7, ticks: 8, workers: 1)
        let two = try StreamingBenchmark.dwell(band: 7, ticks: 8, workers: 2)
        XCTAssertEqual(one, two)
        XCTAssertTrue(one.inBand)
        XCTAssertEqual(one.dwellTicks, 8)
        XCTAssertFalse(one.isMeasured, "8 ticks is short of the minimum dwell")
        XCTAssertTrue(one.line.hasSuffix("RATIO=none FACTOR=none"), one.line)
        let generator = StreamedWorldGenerator(seed: StreamingBenchmark.seed)
        XCTAssertTrue(try StreamingBenchmark.dwellCandidates(band: 7, generator: generator).contains(one.focus))
        XCTAssertGreaterThan(one.generated, 0)
        XCTAssertEqual(one.generated, StreamingBenchmark.dwellGeneratedCount(around: one.focus, generator: generator),
                       "the whole region is resident before the first tick")
        XCTAssertGreaterThanOrEqual(one.livePeak, one.liveEnd)
        XCTAssertLessThan(one.peakTick, 8)
    }
}
