/// Unit tests for the `--phased` benchmark's run line, summary ratios and the
/// worker counts it covers. The per-tick determinism of the schedule itself is
/// covered by PhasedScheduleTests; here we pin the reporting contract that the
/// goal extended from one/four workers to one/two/four.
import XCTest
import SimulationCore
@testable import SimBenchmark

final class SimBenchmarkPhasedRunTests: XCTestCase {
    private func run(scene: String = "sand_avalanche",
                     schedule: SimulationSchedule,
                     p50: UInt64 = 100, p95: UInt64 = 200, max: UInt64 = 300,
                     actingCells: Int = 1_159,
                     digest: UInt64 = 0xABCDEF0123456789,
                     counts: [(material: Material, count: Int)] = [(.sand, 42), (.water, 7)]) -> PhasedBenchmarkRun {
        PhasedBenchmarkRun(sceneName: scene, schedule: schedule, tickCount: 600,
                           tick: (p50: p50, p95: p95, max: max), actingCells: actingCells,
                           digest: digest, materialCounts: counts)
    }

    func testPhasedBenchmarkCoversOneTwoAndFourWorkers() {
        XCTAssertEqual(phasedBenchmarkWorkerCounts, [1, 2, 4])
    }

    func testScanRunLineReportsScanModeAtWorkersZero() {
        let line = run(schedule: .scan).line
        XCTAssertTrue(line.contains("SCENE=sand_avalanche MODE=scan WORKERS=0"), line)
        XCTAssertTrue(line.contains("TICKS=600 P50_TICK_US=100 P95_TICK_US=200 MAX_TICK_US=300"), line)
    }

    func testTwoWorkerPhasedRunLineReportsPhasedModeAndWorkerCount() throws {
        let line = run(schedule: try .phased(workers: 2)).line
        XCTAssertTrue(line.contains("MODE=phased WORKERS=2"), line)
    }

    func testRunLineEmitsDigestAsSixteenHexDigits() {
        let line = run(schedule: .scan, digest: 0xABCDEF0123456789).line
        XCTAssertTrue(line.contains("DIGEST=abcdef0123456789"), line)
    }

    func testRunLineReportsActingCellsAfterMaxTick() throws {
        let line = run(schedule: try .phased(workers: 4), actingCells: 1_159).line
        XCTAssertTrue(line.contains("MAX_TICK_US=300 ACTING_CELLS=1159 DIGEST="), line)
    }

    func testScanRunLineAlsoReportsActingCells() {
        let line = run(schedule: .scan, actingCells: 1_159).line
        XCTAssertTrue(line.contains("WORKERS=0"), line)
        XCTAssertTrue(line.contains("MAX_TICK_US=300 ACTING_CELLS=1159 DIGEST="), line)
    }

    func testRunLineListsEveryNonEmptyMaterialCount() {
        let line = run(schedule: .scan, counts: [(.sand, 42), (.water, 7)]).line
        XCTAssertTrue(line.hasSuffix("COUNTS=sand:42,water:7"), line)
    }

    func testRunLineOmitsCountsFieldContentWhenNoMaterials() {
        let line = run(schedule: .scan, counts: []).line
        XCTAssertTrue(line.hasSuffix("COUNTS="), line)
    }

    func testRunLineAppendsAudioEventsOnlyWhenCounted() {
        var counted = run(schedule: .scan)
        XCTAssertFalse(counted.line.contains("AUDIO_EVENTS"), counted.line)
        counted.audioEvents = 12
        XCTAssertTrue(counted.line.hasSuffix("COUNTS=sand:42,water:7 AUDIO_EVENTS=12"), counted.line)
    }

    func testFormattedRatioKeepsTwoDecimals() {
        XCTAssertEqual(formattedRatio(200, 100), "2.00")
        XCTAssertEqual(formattedRatio(100, 200), "0.50")
        XCTAssertEqual(formattedRatio(100, 150), "0.67")
    }

    func testFormattedRatioTreatsZeroDenominatorAsOne() {
        XCTAssertEqual(formattedRatio(100, 0), "100.00")
        XCTAssertEqual(formattedRatio(0, 0), "0.00")
    }

    func testSummaryLineEmitsFiveRatiosAndDigestMatch() {
        let line = summaryLine(sceneName: "sand_avalanche", scanP50: 200, oneWorkerP50: 100,
                               twoWorkerP50: 80, fourWorkerP50: 60, digestsMatch: true)
        XCTAssertEqual(line, "SCENE=sand_avalanche SPEEDUP_P1_OVER_P2=1.25 SPEEDUP_P1_OVER_P4=1.67 " +
            "SCAN_OVER_P1=2.00 SCAN_OVER_P2=2.50 SCAN_OVER_P4=3.33 PHASED_DIGEST_MATCH=yes")
    }

    func testSummaryLineEmitsNoWhenPhasedDigestsDiffer() {
        let line = summaryLine(sceneName: "sand_avalanche", scanP50: 200, oneWorkerP50: 100,
                               twoWorkerP50: 80, fourWorkerP50: 60, digestsMatch: false)
        XCTAssertTrue(line.hasSuffix("PHASED_DIGEST_MATCH=no"), line)
    }
}
