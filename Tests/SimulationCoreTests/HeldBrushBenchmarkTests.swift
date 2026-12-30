/// `SimBenchmark --held-brush`: the arms' determinism, the exit conditions and
/// the rules for painted cells and the simulated region. No instruction or time
/// figure is asserted. Worlds come from the day's seed.
import Foundation
import GamePresentation
import SimulationCore
import XCTest
@testable import SimBenchmark

final class HeldBrushBenchmarkTests: XCTestCase {
    private typealias Counters = StreamingBenchmark.ProcessWorkCounters

    private struct CounterUnreadable: Error {}

    func testEachArmRepeatsItsDigestAcrossRunsHooksAndWorkerCounts() throws {
        let seed = DailySeed.seed(for: Date())
        var digests: [HeldBrushArm: UInt64] = [:]
        for arm in HeldBrushArm.allCases {
            let context = "arm \(arm.rawValue), seed \(seed)"
            let runs = [
                try runHeldBrushArm(arm, seed: seed, workers: 4, ticks: 20, hooked: false),
                try runHeldBrushArm(arm, seed: seed, workers: 4, ticks: 20, hooked: false),
                try runHeldBrushArm(arm, seed: seed, workers: 4, ticks: 20, hooked: true),
                try runHeldBrushArm(arm, seed: seed, workers: 1, ticks: 20, hooked: false),
            ]
            XCTAssertEqual(Set(runs.map(\.digest)).count, 1, context)
            XCTAssertEqual(Set(runs.map(\.paintedCells)).count, 1, context)
            if arm.brush == nil {
                XCTAssertEqual(runs[0].paintedCells, 0, context)
            } else {
                XCTAssertGreaterThan(runs[0].paintedCells, 0, context)
            }
            digests[arm] = runs[0].digest
        }
        let unpainted = try XCTUnwrap(digests[HeldBrushArm.none], "seed \(seed)")
        for arm in HeldBrushArm.allCases where arm.brush != nil {
            XCTAssertNotEqual(digests[arm], unpainted, "arm \(arm.rawValue), seed \(seed)")
        }
    }

    func testUnreadableCounterFailsWithNonZeroExit() {
        let seed = DailySeed.seed(for: Date())
        let readers: [(name: String, read: () throws -> Counters)] = [
            ("throwing", { throw CounterUnreadable() }),
            ("all zero", { Counters(instructions: 0, cpuNanoseconds: 0) }),
        ]
        for reader in readers {
            let context = "\(reader.name) read, seed \(seed)"
            let result = measureHeldBrushArm(.sandRadius1) {
                try runHeldBrushArm(.sandRadius1, seed: seed, ticks: 2, hooked: $0, readCounters: reader.read)
            }
            XCTAssertFalse(result.failures.isEmpty, context)
            for failure in result.failures {
                guard case .instructionsUnavailable = failure else {
                    XCTFail("unexpected failure \(failure), \(context)")
                    continue
                }
            }
            XCTAssertEqual(heldBrushExitStatus(result.failures), 1, context)
            XCTAssertEqual(result.lines.count, 1 + TickPass.allCases.count, context)
            XCTAssertTrue(result.lines.allSatisfy {
                $0.contains("P50_INSTRUCTIONS=unavailable P95_INSTRUCTIONS=unavailable")
            }, context)
            XCTAssertTrue(result.lines.first?.contains("WITHIN_BOUND=unavailable") == true, context)
        }
    }

    func testArmThatPaintsNothingFailsWithNonZeroExit() throws {
        let seed = DailySeed.seed(for: Date())
        let context = "seed \(seed)"
        // About 78 chunks away, outside the clip.
        let farAway: (Int) -> (dx: Int, dy: Int) = { _ in (dx: 5_000, dy: 5_000) }
        let result = measureHeldBrushArm(.sandRadius16) {
            try runHeldBrushArm(.sandRadius16, seed: seed, ticks: 2, hooked: $0, cursorOffset: farAway)
        }
        XCTAssertEqual(result.failures, [.paintedNothing], context)
        XCTAssertEqual(heldBrushExitStatus(result.failures), 1, context)

        let missed = try runHeldBrushArm(.sandRadius16, seed: seed, ticks: 2, hooked: false, cursorOffset: farAway)
        let unpainted = try runHeldBrushArm(.none, seed: seed, ticks: 2, hooked: false)
        XCTAssertEqual(missed.digest, unpainted.digest, context)
    }

    func testInstructionClockHoldsLastValueOnBackwardsRead() {
        var reads: [UInt64] = [100, 40, 150]
        let clock = InstructionClock { Counters(instructions: reads.removeFirst(), cpuNanoseconds: 0) }
        XCTAssertEqual(clock.now(), 100)
        XCTAssertNil(clock.failure)
        XCTAssertEqual(clock.now(), 100)
        XCTAssertEqual(clock.failure, "the instruction counter went backwards")
        XCTAssertEqual(clock.now(), 150)
    }

    func testOverTheBoundIsReportedButExitsZero() {
        let bound = StreamingBenchmark.TickWork.boundInstructions
        for (p95, verdict) in [(bound, "yes"), (bound + 1, "no")] {
            let report = HeldBrushReport(arm: .sandRadius1, unhooked: syntheticRun(p95: p95),
                                         hooked: syntheticRun(p95: p95))
            XCTAssertTrue(report.lines.first?.contains("WITHIN_BOUND=\(verdict)") == true, "p95 \(p95)")
            XCTAssertEqual(report.failures, [], "p95 \(p95)")
            XCTAssertEqual(heldBrushExitStatus(report.failures), 0, "p95 \(p95)")
        }
    }

    func testDifferingDigestsFailWithNonZeroExit() {
        let report = HeldBrushReport(arm: .sandRadius1, unhooked: syntheticRun(p95: 1, digest: 1),
                                     hooked: syntheticRun(p95: 1, digest: 2))
        XCTAssertEqual(report.failures, [.digestMismatch])
        XCTAssertTrue(report.lines.first?.contains("DIGEST_MATCH=no") == true)
        XCTAssertEqual(heldBrushExitStatus(report.failures), 1)
    }

    func testRunThatStopsPlayingIsReportedAndFails() {
        let result = measureHeldBrushArm(.sandRadius1) { _ in
            throw HeldBrushFailure.notPlaying(tick: 7)
        }
        XCTAssertEqual(result.lines.count, 1)
        XCTAssertTrue(result.lines.first?.contains("ARM=sand_r1 FAILED=") == true)
        XCTAssertTrue(result.lines.first?.contains("tick 7") == true)
        XCTAssertEqual(result.failures, [.notPlaying(tick: 7)])
        XCTAssertEqual(heldBrushExitStatus(result.failures), 1)
    }

    func testCursorDiskStaysClearOfTheBody() {
        for tick in 0..<600 {
            XCTAssertGreaterThan(heldBrushCursorOffset(tick: tick).dx - 15, 2, "tick \(tick)")
        }
    }

    func testPaintedCellRules() {
        let region = ChunkRegion(x: 0...0, y: 0...0)
        let center = CellPosition(x: 32, y: 32)
        let disk = BrushShape.strokeRows(from: center, to: center, radius: 4)
        let diskCells = disk.reduce(0) { $0 + $1.x.count }
        func painted(_ rows: [BrushRow], _ material: SimulationCore.Material,
                     over current: SimulationCore.Material = .empty,
                     body: (CellPosition) -> Bool = { _ in false }) -> Int {
            heldBrushPaintedCells(rows: rows, material: material, region: region, bodyContains: body,
                                  materialAt: { _ in current })
        }

        XCTAssertEqual(painted(disk, .sand), diskCells)
        XCTAssertEqual(painted(disk, .sand, over: .sanctuaryWall), 0)
        XCTAssertEqual(painted(disk, .sand, over: .sand), 0)

        let origin = CellPosition(x: 0, y: 0)
        let corner = BrushShape.strokeRows(from: origin, to: origin, radius: 4)
        let insideRegion = corner.filter { $0.y >= 0 }.reduce(0) { $0 + $1.x.filter { $0 >= 0 }.count }
        XCTAssertLessThan(insideRegion, corner.reduce(0) { $0 + $1.x.count })
        XCTAssertEqual(painted(corner, .sand), insideRegion)

        let body: (CellPosition) -> Bool = { $0.x == center.x }
        let columnCells = disk.filter { $0.x.contains(center.x) }.count
        XCTAssertGreaterThan(columnCells, 0)
        XCTAssertEqual(painted(disk, .sand, body: body), diskCells - columnCells)
        XCTAssertEqual(painted(disk, .water, body: body), diskCells)
    }

    func testRegionMatchesTheAppsClampedView() throws {
        let worldBounds = FixtureViewport.CellRange(x: -256...255, y: -128...127)
        let cornered = try heldBrushRegion(cameraCenter: CellPosition(x: -256, y: 127), worldBounds: worldBounds)
        let clamped = try heldBrushRegion(cameraCenter: CellPosition(x: -106, y: 44), worldBounds: worldBounds)
        XCTAssertEqual(cornered, clamped)
        XCTAssertEqual(cornered, ChunkRegion(x: -14...10, y: -7...7))
    }

    /// A readable run that painted one cell and counted one pass.
    private func syntheticRun(p95: UInt64, digest: UInt64 = 1) -> HeldBrushRun {
        var work = StreamingBenchmark.TickWork()
        work.counter = .measured
        work.instructions = StreamingBenchmark.Percentiles([p95])
        var perPass = [UInt64](repeating: 0, count: TickPass.allCases.count)
        perPass[0] = 1
        return HeldBrushRun(work: work, wallMicroseconds: [1],
                            passSamples: [TickPassSample(perPass: perPass, total: 1)],
                            counterFailure: nil, paintedCells: 1, digest: digest)
    }
}
