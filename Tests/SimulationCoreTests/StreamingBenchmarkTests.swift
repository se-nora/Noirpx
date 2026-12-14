import XCTest
@testable import SimBenchmark
import SimulationCore

/// The `--streaming` driver's path, output keys and pass/fail rules. The run
/// itself (wall time) is exercised only in the slow tier.
final class StreamingBenchmarkTests: XCTestCase {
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
    /// Each band's window lies inside its nominal depth, clear of the 318-row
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
            "STREAMING_RESULT PASS",
        ]
        for key in keys {
            XCTAssertTrue(text.contains(key), "missing \(key)")
        }
        XCTAssertEqual(text.components(separatedBy: "STREAMING_SCREENSHOT").count - 1,
                       StreamedWorldGenerator.bandCount + 2)
        let lines = passingResult().lines
        let growthLines = lines.filter { $0.hasPrefix("STREAMING_GROWTH") }
        XCTAssertEqual(growthLines.count, StreamedWorldGenerator.bandCount + 1)
        XCTAssertEqual(Array(lines.suffix(growthLines.count + 1).dropLast()), growthLines,
                       "the growth lines come right before STREAMING_RESULT")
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
            ("P95", { $0.tick.p95 = 8_001 }),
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
        XCTAssertEqual(corner.columns, 509)
        XCTAssertEqual(corner.rows, 318)
    }
}
