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
                     digest: UInt64 = 0xABCDEF0123456789,
                     counts: [(material: Material, count: Int)] = [(.sand, 42), (.water, 7)]) -> PhasedBenchmarkRun {
        PhasedBenchmarkRun(sceneName: scene, schedule: schedule, tickCount: 600,
                           tick: (p50: p50, p95: p95, max: max),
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

    func testRunLineListsEveryNonEmptyMaterialCount() {
        let line = run(schedule: .scan, counts: [(.sand, 42), (.water, 7)]).line
        XCTAssertTrue(line.hasSuffix("COUNTS=sand:42,water:7"), line)
    }

    func testRunLineOmitsCountsFieldContentWhenNoMaterials() {
        let line = run(schedule: .scan, counts: []).line
        XCTAssertTrue(line.hasSuffix("COUNTS="), line)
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

    func testSummaryLineEmitsFiveRatiosAndDigestMatch() throws {
        // Build a summary line the same way runPhasedMode does.
        let scan = run(schedule: .scan, p50: 200, p95: 300, max: 400, digest: 0x1111111111111111)
        let p1 = run(schedule: try .phased(workers: 1), p50: 100, p95: 200, max: 300, digest: 0x2222222222222222)
        let p2 = run(schedule: try .phased(workers: 2), p50: 80, p95: 150, max: 250, digest: 0x2222222222222222)
        let p4 = run(schedule: try .phased(workers: 4), p50: 60, p95: 120, max: 200, digest: 0x2222222222222222)

        let digestsMatch = p1.digest == p2.digest && p2.digest == p4.digest
        let summary = "SCENE=\(scan.sceneName) " +
            "SPEEDUP_P1_OVER_P2=\(formattedRatio(p1.tick.p50, p2.tick.p50)) " +
            "SPEEDUP_P1_OVER_P4=\(formattedRatio(p1.tick.p50, p4.tick.p50)) " +
            "SCAN_OVER_P1=\(formattedRatio(scan.tick.p50, p1.tick.p50)) " +
            "SCAN_OVER_P2=\(formattedRatio(scan.tick.p50, p2.tick.p50)) " +
            "SCAN_OVER_P4=\(formattedRatio(scan.tick.p50, p4.tick.p50)) " +
            "PHASED_DIGEST_MATCH=\(digestsMatch ? "yes" : "no")"

        XCTAssertTrue(summary.contains("SPEEDUP_P1_OVER_P2=1.25"), summary)
        XCTAssertTrue(summary.contains("SPEEDUP_P1_OVER_P4=1.67"), summary)
        XCTAssertTrue(summary.contains("SCAN_OVER_P1=2.00"), summary)
        XCTAssertTrue(summary.contains("SCAN_OVER_P2=2.50"), summary)
        XCTAssertTrue(summary.contains("SCAN_OVER_P4=3.33"), summary)
        XCTAssertTrue(summary.contains("PHASED_DIGEST_MATCH=yes"), summary)
    }

    func testSummaryLineEmitsNoWhenPhasedDigestsDiffer() throws {
        let p1 = run(schedule: try .phased(workers: 1), p50: 100, digest: 0xAAAAAAAAAAAAAAAA)
        let p2 = run(schedule: try .phased(workers: 2), p50: 80, digest: 0xBBBBBBBBBBBBBBBB)
        let p4 = run(schedule: try .phased(workers: 4), p50: 60, digest: 0xCCCCCCCCCCCCCCCC)
        let scan = run(schedule: .scan, p50: 200, digest: 0x1111111111111111)

        let digestsMatch = p1.digest == p2.digest && p2.digest == p4.digest
        let summary = "SCENE=\(scan.sceneName) " +
            "SPEEDUP_P1_OVER_P2=\(formattedRatio(p1.tick.p50, p2.tick.p50)) " +
            "SPEEDUP_P1_OVER_P4=\(formattedRatio(p1.tick.p50, p4.tick.p50)) " +
            "SCAN_OVER_P1=\(formattedRatio(scan.tick.p50, p1.tick.p50)) " +
            "SCAN_OVER_P2=\(formattedRatio(scan.tick.p50, p2.tick.p50)) " +
            "SCAN_OVER_P4=\(formattedRatio(scan.tick.p50, p4.tick.p50)) " +
            "PHASED_DIGEST_MATCH=\(digestsMatch ? "yes" : "no")"

        XCTAssertTrue(summary.contains("PHASED_DIGEST_MATCH=no"), summary)
    }
}
