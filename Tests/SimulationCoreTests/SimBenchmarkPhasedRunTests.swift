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
                     instructions: UInt64 = 123_456_789,
                     counts: [(material: Material, count: Int)] = [(.sand, 42), (.water, 7)]) -> PhasedBenchmarkRun {
        PhasedBenchmarkRun(sceneName: scene, schedule: schedule, tickCount: 600,
                           tick: (p50: p50, p95: p95, max: max), actingCells: actingCells,
                           digest: digest, instructions: instructions, materialCounts: counts)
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
        XCTAssertTrue(counted.line.hasSuffix("INSTRUCTIONS=123456789 COUNTS=sand:42,water:7 AUDIO_EVENTS=12"),
                      counted.line)
    }

    func testScanRunLineWithoutSinkHasEveryFieldInOrder() {
        XCTAssertEqual(run(schedule: .scan).line,
                       "SCENE=sand_avalanche MODE=scan WORKERS=0 TICKS=600 P50_TICK_US=100 P95_TICK_US=200 " +
                       "MAX_TICK_US=300 ACTING_CELLS=1159 DIGEST=abcdef0123456789 INSTRUCTIONS=123456789 " +
                       "COUNTS=sand:42,water:7")
    }

    func testEveryScheduleRunLineCarriesInstructionsBetweenDigestAndCounts() throws {
        var schedules: [SimulationSchedule] = [.scan]
        for workers in phasedBenchmarkWorkerCounts {
            schedules.append(try .phased(workers: workers))
        }
        for schedule in schedules {
            let line = run(schedule: schedule).line
            XCTAssertTrue(line.contains("DIGEST=abcdef0123456789 INSTRUCTIONS=123456789 COUNTS="), line)
        }
    }

    func testScheduleLabelNamesScanAndPhasedWorkerCount() throws {
        XCTAssertEqual(phasedScheduleLabel(.scan), "scan")
        for workers in phasedBenchmarkWorkerCounts {
            XCTAssertEqual(phasedScheduleLabel(try .phased(workers: workers)), "phased-\(workers)")
        }
    }

    private func counters(_ instructions: UInt64) -> StreamingBenchmark.ProcessWorkCounters {
        StreamingBenchmark.ProcessWorkCounters(instructions: instructions, cpuNanoseconds: 0)
    }

    /// A reader that returns `reads` in order and throws `readFailure` for a nil entry.
    private func scriptedReader(_ reads: [UInt64?]) -> () throws -> StreamingBenchmark.ProcessWorkCounters {
        var next = 0
        return {
            defer { next += 1 }
            guard next < reads.count, let instructions = reads[next] else {
                throw StreamingBenchmark.ProcessWorkCounters.ReadError.rusageFailed(status: -1, errno: 3)
            }
            return StreamingBenchmark.ProcessWorkCounters(instructions: instructions, cpuNanoseconds: 0)
        }
    }

    private func assertInstructionsError(_ error: Error, containing cause: String,
                                         file: StaticString = #filePath, line: UInt = #line) {
        guard let failure = error as? PhasedInstructionsError else {
            return XCTFail("expected PhasedInstructionsError, got \(error)", file: file, line: line)
        }
        XCTAssertEqual(failure.sceneName, "sand_avalanche", file: file, line: line)
        XCTAssertEqual(failure.scheduleLabel, "phased-2", file: file, line: line)
        XCTAssertTrue(failure.description.contains("sand_avalanche"), failure.description, file: file, line: line)
        XCTAssertTrue(failure.description.contains("phased-2"), failure.description, file: file, line: line)
        XCTAssertTrue(failure.description.contains(cause), failure.description, file: file, line: line)
    }

    private func measure(reads: [UInt64?], sectionRuns: inout Int) throws
        -> (value: String, instructions: UInt64) {
        var runs = 0
        defer { sectionRuns = runs }
        return try measuringInstructions(
            sceneName: "sand_avalanche", scheduleLabel: "phased-2",
            read: scriptedReader(reads),
            section: {
                runs += 1
                return "ran"
            })
    }

    func testMeasuringInstructionsReturnsTheDeltaAndTheSectionValue() throws {
        var sectionRuns = 0
        let result = try measure(reads: [1_000, 1_500], sectionRuns: &sectionRuns)
        XCTAssertEqual(result.instructions, 500)
        XCTAssertEqual(result.value, "ran")
        XCTAssertEqual(sectionRuns, 1)
    }

    func testMeasuringInstructionsReadsTheCounterExactlyTwice() throws {
        var reads = 0
        let result = try measuringInstructions(
            sceneName: "sand_avalanche", scheduleLabel: "scan",
            read: {
                reads += 1
                return counters(UInt64(reads) * 1_000)
            },
            section: { 7 })
        XCTAssertEqual(result.value, 7)
        XCTAssertEqual(result.instructions, 1_000)
        XCTAssertEqual(reads, 2)
    }

    func testMeasuringInstructionsFailsOnZeroDeltaWithoutTimeFallback() {
        var sectionRuns = 0
        XCTAssertThrowsError(try measure(reads: [1_000, 1_000], sectionRuns: &sectionRuns)) {
            assertInstructionsError($0, containing: "0 instructions")
        }
        XCTAssertEqual(sectionRuns, 1)
    }

    func testMeasuringInstructionsFailsWhenTheCounterWentBackwards() {
        var sectionRuns = 0
        XCTAssertThrowsError(try measure(reads: [1_000, 900], sectionRuns: &sectionRuns)) {
            assertInstructionsError($0, containing: "went backwards (before 1000, after 900)")
        }
    }

    func testMeasuringInstructionsFailsWithoutRunningTheSectionWhenTheFirstReadThrows() {
        var sectionRuns = 0
        XCTAssertThrowsError(try measure(reads: [nil], sectionRuns: &sectionRuns)) {
            assertInstructionsError($0, containing: "proc_pid_rusage failed")
            assertInstructionsError($0, containing: "before the section")
        }
        XCTAssertEqual(sectionRuns, 0)
    }

    func testMeasuringInstructionsFailsWhenTheSecondReadThrows() {
        var sectionRuns = 0
        XCTAssertThrowsError(try measure(reads: [1_000, nil], sectionRuns: &sectionRuns)) {
            assertInstructionsError($0, containing: "proc_pid_rusage failed")
            assertInstructionsError($0, containing: "after the section")
        }
        XCTAssertEqual(sectionRuns, 1)
    }

    func testMeasuringInstructionsPropagatesSectionErrorsUnwrapped() {
        struct SectionFailure: Error, Equatable {}
        var reads = 0
        XCTAssertThrowsError(try measuringInstructions(
            sceneName: "sand_avalanche", scheduleLabel: "scan",
            read: {
                reads += 1
                return counters(1_000)
            },
            section: { throw SectionFailure() } as () throws -> Int)
        ) { XCTAssertEqual($0 as? SectionFailure, SectionFailure()) }
        XCTAssertEqual(reads, 1)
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
