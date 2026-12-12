import XCTest
@testable import SimBenchmark
import SimulationCore

/// The `--streaming` growth report: per-band line content, ratio arithmetic,
/// which ticks a band samples, and the explicit failure of an unmeasured band.
final class StreamingGrowthTests: XCTestCase {
    private let generator = StreamedWorldGenerator(seed: StreamingBenchmark.seed)

    /// Four measured bands; band 3 grows by 3.
    private func completeReport() -> StreamingGrowth.Report {
        StreamingGrowth.Report(
            bands: [
                StreamingGrowth.Band(band: 0, sampleTicks: 900, generatedPeak: 138, livePeak: 138),
                StreamingGrowth.Band(band: 1, sampleTicks: 900, generatedPeak: 138, livePeak: 138),
                StreamingGrowth.Band(band: 2, sampleTicks: 900, generatedPeak: 38, livePeak: 38),
                StreamingGrowth.Band(band: 3, sampleTicks: 40, generatedPeak: 75, livePeak: 225),
            ],
            peak: StreamingGrowth.Peak(tick: 3_900, focus: CellPosition(x: 8_192, y: -31_000), band: 3,
                                       depths: 30_656...31_231, live: 225, generated: 75))
    }

    private func region(y: ClosedRange<Int>) -> ChunkRegion {
        ChunkRegion(x: 124...132, y: y)
    }

    func testBandLineCarriesSampleTicksPeaksRatioAndFactor() {
        let band = StreamingGrowth.Band(band: 3, sampleTicks: 40, generatedPeak: 75, livePeak: 225)
        XCTAssertEqual(band.line,
                       "STREAMING_GROWTH BAND=3 SAMPLE_TICKS=40 GENERATED_PEAK=75 LIVE_PEAK=225 RATIO=3.000 FACTOR=3")
        let report = completeReport()
        XCTAssertTrue(report.isComplete)
        XCTAssertEqual(report.lines.count, 5)
        XCTAssertEqual(report.lines[3], band.line)
        XCTAssertEqual(report.lines[4], "STREAMING_GROWTH_PEAK TICK=3900 FOCUS=8192,-31000 BAND=3 " +
                                        "DEPTHS=30656...31231 LIVE=225 GENERATED=75")
    }

    func testRatioIsLivePeakOverGeneratedPeakAndFactorRoundsUp() {
        let cases: [(live: Int, generated: Int, ratio: String, factor: Int)] = [
            (225, 75, "3.000", 3), (226, 75, "3.014", 4), (150, 75, "2.000", 2), (50, 75, "0.667", 1),
        ]
        for (live, generated, ratio, factor) in cases {
            let band = StreamingGrowth.Band(band: 3, sampleTicks: 1, generatedPeak: generated, livePeak: live)
            XCTAssertEqual(band.factor, factor, "\(live)/\(generated)")
            XCTAssertTrue(band.line.hasSuffix("RATIO=\(ratio) FACTOR=\(factor)"), band.line)
        }
    }

    private func assertFailsTheRun(_ report: StreamingGrowth.Report, file: StaticString = #filePath,
                                   line: UInt = #line) {
        XCTAssertFalse(report.isComplete, file: file, line: line)
        var result = StreamingBenchmark.Result()
        result.growth = report
        XCTAssertTrue(result.failures.contains("GROWTH_UNMEASURED"), "\(result.failures)", file: file, line: line)
        XCTAssertTrue(result.lines.last?.contains("GROWTH_UNMEASURED") ?? false, file: file, line: line)
    }

    func testBandWithoutSampleTicksFailsTheRun() {
        var report = completeReport()
        report.bands[2] = StreamingGrowth.Band(band: 2)
        XCTAssertEqual(report.lines[2],
                       "STREAMING_GROWTH BAND=2 SAMPLE_TICKS=0 GENERATED_PEAK=0 LIVE_PEAK=0 RATIO=none FACTOR=none")
        XCTAssertNil(report.bands[2].factor)
        assertFailsTheRun(report)
    }

    func testBandWithZeroGeneratedPeakFailsTheRun() {
        var report = completeReport()
        report.bands[3] = StreamingGrowth.Band(band: 3, sampleTicks: 40, generatedPeak: 0, livePeak: 12)
        XCTAssertEqual(report.lines[3],
                       "STREAMING_GROWTH BAND=3 SAMPLE_TICKS=40 GENERATED_PEAK=0 LIVE_PEAK=12 RATIO=none FACTOR=none")
        assertFailsTheRun(report)
    }

    func testMissingBandFailsTheRun() {
        var threeBands = completeReport()
        threeBands.bands.removeLast()
        XCTAssertEqual(threeBands.lines.count, 5, "a missing band still prints its line")
        XCTAssertTrue(threeBands.lines[3].hasSuffix("RATIO=none FACTOR=none"))
        assertFailsTheRun(threeBands)
        var reordered = completeReport()
        reordered.bands.swapAt(0, 1)
        assertFailsTheRun(reordered)
        let unset = StreamingGrowth.Report()
        XCTAssertEqual(unset.lines.last, "STREAMING_GROWTH_PEAK none")
        assertFailsTheRun(unset)
    }

    func testTickIsSampledOnlyInsideOneBandsNominalDepth() {
        XCTAssertEqual(StreamingGrowth.band(of: region(y: -511 ... -503)), 3, "deepest row at depth 32,703")
        XCTAssertNil(StreamingGrowth.band(of: region(y: -512 ... -504)), "deepest row at depth 32,767 is border")
        XCTAssertEqual(StreamingGrowth.band(of: region(y: -400 ... -392)), 3, "shallowest row at depth 25,024")
        XCTAssertNil(StreamingGrowth.band(of: region(y: -399 ... -391)), "shallowest row at depth 24,960")
        XCTAssertEqual(StreamingGrowth.depths(of: region(y: -400 ... -392)), 25_024...25_599)
        // Rows -136...-128 hold depths 8,128...8,703, across the band 0/1 boundary range.
        XCTAssertNil(StreamingGrowth.band(of: region(y: -136 ... -128)))
        XCTAssertEqual(StreamingGrowth.band(of: region(y: -20 ... -12)), 0)

        var growth = StreamingGrowth(generator: generator)
        let initial = growth.report
        growth.sample(tick: 0, focus: CellPosition(x: 8_192, y: -100), region: nil, live: 50) { _ in true }
        XCTAssertEqual(growth.report, initial, "a tick without a region records nothing")
        XCTAssertEqual(growth.computedChunkCount, 0)
        growth.sample(tick: 1, focus: CellPosition(x: 8_192, y: -8_448), region: region(y: -136 ... -128),
                      live: 40) { _ in false }
        XCTAssertEqual(growth.report.bands.map(\.sampleTicks), [0, 0, 0, 0], "a straddling tick samples no band")
        XCTAssertEqual(growth.report.peak?.band, nil)
        XCTAssertEqual(growth.report.peak?.live, 40, "a straddling tick may still be the peak")
        growth.sample(tick: 2, focus: CellPosition(x: 8_192, y: -29_000), region: region(y: -458 ... -450),
                      live: 30) { _ in false }
        XCTAssertEqual(growth.report.bands.map(\.sampleTicks), [0, 0, 0, 1])
        XCTAssertEqual(growth.report.bands[3].livePeak, 30)
        XCTAssertEqual(growth.report.peak?.tick, 1)
    }

    func testGeneratedCountSkipsNonResidentChunksAndIsMemoized() {
        let region = ChunkRegion(x: 20...28, y: -100 ... -92)
        let evenColumns: (ChunkPosition) -> Bool = { $0.x.isMultiple(of: 2) }
        var expected = 0
        var all = 0
        for position in region.positions {
            let width = Simulation.chunkWidth
            let count = generator.actingCellCount(in: CellRect(minX: position.x * width, minY: position.y * width,
                                                               maxX: position.x * width + width - 1,
                                                               maxY: position.y * width + width - 1))
            all += count
            if evenColumns(position) { expected += count }
        }
        XCTAssertGreaterThan(all, expected, "the skipped columns must hold acting cells")
        var growth = StreamingGrowth(generator: generator)
        XCTAssertEqual(growth.generatedActingCells(in: region, isResident: evenColumns), expected)
        XCTAssertEqual(growth.computedChunkCount, 5 * 9, "only resident chunks are counted")
        XCTAssertEqual(growth.generatedActingCells(in: region, isResident: evenColumns), expected)
        XCTAssertEqual(growth.computedChunkCount, 5 * 9, "a counted chunk is not counted again")
        XCTAssertEqual(growth.generatedActingCells(in: region) { _ in true }, all)
        XCTAssertEqual(growth.computedChunkCount, 9 * 9)
    }

    func testPeakLineNamesFirstTickOfTheGreatestLiveCount() {
        var growth = StreamingGrowth(generator: generator)
        let band3 = region(y: -458 ... -450)
        for (tick, live) in [10, 30, 30, 20].enumerated() {
            growth.sample(tick: tick, focus: CellPosition(x: 8_192 + tick, y: -29_000), region: band3,
                          live: live) { _ in false }
        }
        XCTAssertEqual(growth.report.peak?.line, "STREAMING_GROWTH_PEAK TICK=1 FOCUS=8193,-29000 BAND=3 " +
                                                 "DEPTHS=28736...29311 LIVE=30 GENERATED=0")
        XCTAssertEqual(growth.report.bands[3].sampleTicks, 4)
        XCTAssertEqual(growth.report.bands[3].livePeak, 30)
        growth.sample(tick: 4, focus: CellPosition(x: 8_192, y: -8_448), region: region(y: -136 ... -128),
                      live: 31) { _ in false }
        XCTAssertEqual(growth.report.peak?.line, "STREAMING_GROWTH_PEAK TICK=4 FOCUS=8192,-8448 BAND=none " +
                                                 "DEPTHS=8128...8703 LIVE=31 GENERATED=0")
    }

    func testLiveAndGeneratedCountTheSameRegionBeforeAnyTick() throws {
        var world = try StreamedWorld(seed: StreamingBenchmark.seed)
        // The band-3 focus on the `SimBenchmark --streaming` traverse (y = -32,256, x in steps of 64) whose
        // simulated region holds the most generated lava: 12 acting cells, the band's measured generated peak.
        _ = try world.recenter(on: CellPosition(x: 6_976, y: -32_256))
        let region = try XCTUnwrap(world.simulatedRegion)
        XCTAssertEqual(StreamingGrowth.band(of: region), 3)
        var growth = StreamingGrowth(generator: world.generator)
        let generated = growth.generatedActingCells(in: region) { world.isResident($0) }
        XCTAssertGreaterThan(generated, 0)
        XCTAssertEqual(generated, world.stats.actingCellsInSimulatedRegion)
    }
}
