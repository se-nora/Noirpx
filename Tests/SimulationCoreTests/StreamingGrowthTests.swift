import XCTest
@testable import SimBenchmark
import SimulationCore

/// The `--streaming` growth report: per-band line content, ratio arithmetic,
/// which ticks a band samples, and the explicit failure of an unmeasured band.
final class StreamingGrowthTests: XCTestCase {
    private let generator = StreamedWorldGenerator(seed: StreamingBenchmark.seed)

    /// Eight measured bands; band 3 grows by 3.
    private func completeReport() -> StreamingGrowth.Report {
        StreamingGrowth.Report(
            bands: [
                StreamingGrowth.Band(band: 0, sampleTicks: 900, generatedPeak: 138, livePeak: 138),
                StreamingGrowth.Band(band: 1, sampleTicks: 900, generatedPeak: 138, livePeak: 138),
                StreamingGrowth.Band(band: 2, sampleTicks: 900, generatedPeak: 38, livePeak: 38),
                StreamingGrowth.Band(band: 3, sampleTicks: 40, generatedPeak: 75, livePeak: 225),
                StreamingGrowth.Band(band: 4, sampleTicks: 400, generatedPeak: 50, livePeak: 50),
                StreamingGrowth.Band(band: 5, sampleTicks: 400, generatedPeak: 50, livePeak: 50),
                StreamingGrowth.Band(band: 6, sampleTicks: 400, generatedPeak: 50, livePeak: 50),
                StreamingGrowth.Band(band: 7, sampleTicks: 2_000, generatedPeak: 60, livePeak: 60),
            ],
            peak: StreamingGrowth.Peak(tick: 1_700, focus: CellPosition(x: 8_192, y: -14_000), band: 3,
                                       depths: 13_696...14_271, live: 225, generated: 75))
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
        XCTAssertEqual(report.lines.count, 9)
        XCTAssertEqual(report.lines[3], band.line)
        XCTAssertEqual(report.lines[8], "STREAMING_GROWTH_PEAK TICK=1700 FOCUS=8192,-14000 BAND=3 " +
                                        "DEPTHS=13696...14271 LIVE=225 GENERATED=75")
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
        var sevenBands = completeReport()
        sevenBands.bands.removeLast()
        XCTAssertEqual(sevenBands.lines.count, 9, "a missing band still prints its line")
        XCTAssertTrue(sevenBands.lines[7].hasSuffix("RATIO=none FACTOR=none"))
        assertFailsTheRun(sevenBands)
        var reordered = completeReport()
        reordered.bands.swapAt(0, 1)
        assertFailsTheRun(reordered)
        let unset = StreamingGrowth.Report()
        XCTAssertEqual(unset.lines.last, "STREAMING_GROWTH_PEAK none")
        assertFailsTheRun(unset)
    }

    func testTickIsSampledOnlyInsideOneBandsNominalDepth() {
        XCTAssertEqual(StreamingGrowth.band(of: region(y: -511 ... -503)), 7, "deepest row at depth 32,703")
        XCTAssertNil(StreamingGrowth.band(of: region(y: -512 ... -504)), "deepest row at depth 32,767 is border")
        XCTAssertEqual(StreamingGrowth.band(of: region(y: -464 ... -456)), 7, "shallowest row at depth 29,120")
        XCTAssertNil(StreamingGrowth.band(of: region(y: -463 ... -455)), "shallowest row at depth 29,056")
        XCTAssertEqual(StreamingGrowth.depths(of: region(y: -464 ... -456)), 29_120...29_695)
        // Rows -136...-128 hold depths 8,128...8,703, across the band 1/2 boundary range.
        XCTAssertNil(StreamingGrowth.band(of: region(y: -136 ... -128)))
        XCTAssertEqual(StreamingGrowth.band(of: region(y: -20 ... -12)), 0)

        var growth = StreamingGrowth(generator: generator)
        let initial = growth.report
        growth.sample(tick: 0, focus: CellPosition(x: 8_192, y: -100), region: nil, live: 50) { _ in true }
        XCTAssertEqual(growth.report, initial, "a tick without a region records nothing")
        XCTAssertEqual(growth.computedChunkCount, 0)
        growth.sample(tick: 1, focus: CellPosition(x: 8_192, y: -8_448), region: region(y: -136 ... -128),
                      live: 40) { _ in false }
        XCTAssertEqual(growth.report.bands.map(\.sampleTicks), [0, 0, 0, 0, 0, 0, 0, 0],
                       "a straddling tick samples no band")
        XCTAssertEqual(growth.report.peak?.band, nil)
        XCTAssertEqual(growth.report.peak?.live, 40, "a straddling tick may still be the peak")
        growth.sample(tick: 2, focus: CellPosition(x: 8_192, y: -29_400), region: region(y: -464 ... -456),
                      live: 30) { _ in false }
        XCTAssertEqual(growth.report.bands.map(\.sampleTicks), [0, 0, 0, 0, 0, 0, 0, 1])
        XCTAssertEqual(growth.report.bands[7].livePeak, 30)
        XCTAssertEqual(growth.report.peak?.tick, 1)
    }

    func testGeneratedCountSkipsNonResidentChunksAndIsMemoized() {
        // Band 7 near the traverse's densest focus; the odd columns hold 4 of its 43 acting cells.
        let region = ChunkRegion(x: 52...60, y: -508 ... -500)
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
        let band7 = region(y: -464 ... -456)
        for (tick, live) in [10, 30, 30, 20].enumerated() {
            growth.sample(tick: tick, focus: CellPosition(x: 8_192 + tick, y: -29_400), region: band7,
                          live: live) { _ in false }
        }
        XCTAssertEqual(growth.report.peak?.line, "STREAMING_GROWTH_PEAK TICK=1 FOCUS=8193,-29400 BAND=7 " +
                                                 "DEPTHS=29120...29695 LIVE=30 GENERATED=0")
        XCTAssertEqual(growth.report.bands[7].sampleTicks, 4)
        XCTAssertEqual(growth.report.bands[7].livePeak, 30)
        growth.sample(tick: 4, focus: CellPosition(x: 8_192, y: -8_448), region: region(y: -136 ... -128),
                      live: 31) { _ in false }
        XCTAssertEqual(growth.report.peak?.line, "STREAMING_GROWTH_PEAK TICK=4 FOCUS=8192,-8448 BAND=none " +
                                                 "DEPTHS=8128...8703 LIVE=31 GENERATED=0")
    }

    func testLiveAndGeneratedCountTheSameRegionBeforeAnyTick() throws {
        var world = try StreamedWorld(seed: StreamingBenchmark.seed)
        // The band-7 focus on the `SimBenchmark --streaming` traverse (y = -32,256, x in steps of 64) whose
        // simulated region holds the most generated acting cells (magic and acid pockets): 74.
        _ = try world.recenter(on: CellPosition(x: 3_712, y: -32_256))
        let region = try XCTUnwrap(world.simulatedRegion)
        XCTAssertEqual(StreamingGrowth.band(of: region), 7)
        var growth = StreamingGrowth(generator: world.generator)
        let generated = growth.generatedActingCells(in: region) { world.isResident($0) }
        XCTAssertGreaterThan(generated, 0)
        XCTAssertEqual(generated, world.stats.actingCellsInSimulatedRegion)
    }

    /// Eight measured dwells of the minimum length; band 7 grows 92 over 74.
    private func completeDwell() -> [StreamingGrowth.Dwell] {
        (0..<StreamedWorldGenerator.bandCount).map { band in
            StreamingGrowth.Dwell(band: band, focus: CellPosition(x: 9_214, y: -100 - 4_096 * band), inBand: true,
                                  dwellTicks: StreamingBenchmark.minimumDwellTicks, generated: band == 7 ? 74 : 10,
                                  livePeak: band == 7 ? 92 : 10, liveEnd: band == 7 ? 80 : 10, peakTick: 0)
        }
    }

    private func dwellResult(_ dwell: [StreamingGrowth.Dwell]) -> StreamingBenchmark.Result {
        var result = StreamingBenchmark.Result()
        result.dwell = dwell
        return result
    }

    func testDwellLineCarriesEveryKey() {
        let dwell = StreamingGrowth.Dwell(band: 7, focus: CellPosition(x: 3_712, y: -32_256), inBand: true,
                                          dwellTicks: 3_600, generated: 74, livePeak: 92, liveEnd: 81, peakTick: 1_204)
        XCTAssertTrue(dwell.isMeasured)
        XCTAssertEqual(dwell.ratioThousandths, 1_244)
        XCTAssertEqual(dwell.factor, 2)
        XCTAssertEqual(dwell.line, "STREAMING_DWELL BAND=7 FOCUS=3712,-32256 DWELL_TICKS=3600 GENERATED=74 " +
                                   "LIVE_PEAK=92 LIVE_END=81 PEAK_TICK=1204 RATIO=1.244 FACTOR=2")
        let complete = completeDwell()
        XCTAssertTrue(StreamingGrowth.dwellIsComplete(complete))
        let lines = StreamingGrowth.dwellLines(complete)
        XCTAssertEqual(lines.count, StreamedWorldGenerator.bandCount)
        XCTAssertEqual(lines, complete.map(\.line), "one line per band in band order")
        XCTAssertFalse(dwellResult(complete).failures.contains("DWELL_UNMEASURED"))
        XCTAssertFalse(dwellResult(complete).failures.contains("DWELL_ACTING_CEILING"))
    }

    func testSharedRatioArithmeticRoundsUpAndIsNilWithoutGeneratedCells() {
        XCTAssertEqual(StreamingGrowth.factor(live: 92, generated: 74), 2)
        XCTAssertEqual(StreamingGrowth.factor(live: 74, generated: 74), 1)
        XCTAssertEqual(StreamingGrowth.ratioThousandths(live: 50, generated: 75), 667)
        XCTAssertNil(StreamingGrowth.factor(live: 12, generated: 0))
        XCTAssertNil(StreamingGrowth.ratioThousandths(live: 12, generated: -1))
        XCTAssertEqual(StreamingGrowth.ratioText(3_014), "3.014")
        XCTAssertEqual(StreamingGrowth.ratioText(nil), "none")
    }

    private func assertDwellFailsTheRun(_ entry: StreamingGrowth.Dwell, file: StaticString = #filePath,
                                        line: UInt = #line) {
        XCTAssertFalse(entry.isMeasured, file: file, line: line)
        XCTAssertNil(entry.factor, file: file, line: line)
        XCTAssertTrue(entry.line.hasSuffix("RATIO=none FACTOR=none"), entry.line, file: file, line: line)
        var dwell = completeDwell()
        dwell[entry.band] = entry
        XCTAssertFalse(StreamingGrowth.dwellIsComplete(dwell), file: file, line: line)
        let result = dwellResult(dwell)
        XCTAssertTrue(result.failures.contains("DWELL_UNMEASURED"), "\(result.failures)", file: file, line: line)
        XCTAssertTrue(result.lines.last?.contains("DWELL_UNMEASURED") ?? false, file: file, line: line)
    }

    func testUnmeasuredDwellFailsTheRun() {
        let measured = completeDwell()[3]
        var zeroGenerated = measured
        zeroGenerated.generated = 0
        assertDwellFailsTheRun(zeroGenerated)
        var outsideBand = measured
        outsideBand.inBand = false
        assertDwellFailsTheRun(outsideBand)
        var short = measured
        short.dwellTicks = StreamingBenchmark.minimumDwellTicks - 1
        assertDwellFailsTheRun(short)
        XCTAssertEqual(short.line, "STREAMING_DWELL BAND=3 FOCUS=9214,-12388 DWELL_TICKS=3599 GENERATED=10 " +
                                   "LIVE_PEAK=10 LIVE_END=10 PEAK_TICK=0 RATIO=none FACTOR=none")
    }

    func testDwellRegionMustBeAFullRegionInsideTheBand() {
        let full = region(y: -511 ... -503)
        XCTAssertTrue(StreamingGrowth.dwellRegionIsInBand(full, band: 7))
        XCTAssertFalse(StreamingGrowth.dwellRegionIsInBand(full, band: 6), "a region of another band")
        XCTAssertFalse(StreamingGrowth.dwellRegionIsInBand(region(y: -136 ... -128), band: 1),
                       "a region across a band boundary")
        XCTAssertFalse(StreamingGrowth.dwellRegionIsInBand(ChunkRegion(x: 0...4, y: -511 ... -503), band: 7),
                       "a region the world edge clamped")
        XCTAssertFalse(StreamingGrowth.dwellRegionIsInBand(ChunkRegion(x: 124...132, y: -511 ... -505), band: 7),
                       "a region short of 9 rows")
        XCTAssertFalse(StreamingGrowth.dwellRegionIsInBand(nil, band: 7), "no step yet")
        // A clamped region yields an out-of-band dwell, which fails the run.
        var clamped = completeDwell()[7]
        clamped.inBand = StreamingGrowth.dwellRegionIsInBand(ChunkRegion(x: 0...4, y: -511 ... -503), band: 7)
        assertDwellFailsTheRun(clamped)
    }

    func testMissingDwellBandPrintsNoneAndFailsTheRun() {
        var sevenBands = completeDwell()
        sevenBands.removeLast()
        let lines = StreamingGrowth.dwellLines(sevenBands)
        XCTAssertEqual(lines.count, StreamedWorldGenerator.bandCount, "a missing band still prints its line")
        XCTAssertEqual(lines[7], "STREAMING_DWELL BAND=7 none")
        XCTAssertFalse(StreamingGrowth.dwellIsComplete(sevenBands))
        XCTAssertTrue(dwellResult(sevenBands).failures.contains("DWELL_UNMEASURED"))
        var reordered = completeDwell()
        reordered.swapAt(0, 1)
        XCTAssertFalse(StreamingGrowth.dwellIsComplete(reordered))
        XCTAssertEqual(StreamingGrowth.dwellLines([]), (0..<StreamedWorldGenerator.bandCount).map {
            "STREAMING_DWELL BAND=\($0) none"
        })
        XCTAssertTrue(StreamingBenchmark.Result().failures.contains("DWELL_UNMEASURED"), "an unset dwell fails")
    }

    func testDwellAboveTheActingCeilingFailsTheRun() {
        var dwell = completeDwell()
        dwell[6].livePeak = StreamedWorld.maxActingCellsInSimulatedRegion
        XCTAssertEqual(StreamedWorld.maxActingCellsInSimulatedRegion, 3_328)
        XCTAssertFalse(dwell[6].exceedsCeiling, "reaching the ceiling is not a breach")
        XCTAssertFalse(dwellResult(dwell).failures.contains("DWELL_ACTING_CEILING"))
        dwell[6].livePeak = 3_329
        XCTAssertTrue(dwell[6].exceedsCeiling)
        XCTAssertTrue(dwellResult(dwell).failures.contains("DWELL_ACTING_CEILING"))
        XCTAssertFalse(dwellResult(dwell).failures.contains("DWELL_UNMEASURED"))
    }
}
