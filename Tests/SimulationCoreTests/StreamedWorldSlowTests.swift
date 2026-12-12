import XCTest
@testable import SimBenchmark
@testable import SimulationCore

/// Slow tier (NOIRPX_SLOW_TESTS=1) for the streamed world: the full
/// `--streaming` descent and traverse against the ceilings and the tick
/// budget, and the replay script on 1 and 4 workers compared by digest on
/// every tick. A failure here is answered with a change, not a rerun.
final class StreamedWorldSlowTests: XCTestCase {
    func testFullDescentMeetsCeilingsAndTickBudget() throws {
        try skipUnlessSlowTier()
        let result = try StreamingBenchmark.run(screenshotsDirectory: nil)
        for line in result.lines {
            print(line)
        }
        XCTAssertEqual(result.failures, [], result.lines.joined(separator: "\n"))
        XCTAssertEqual(result.descentTicks, 4_096)
        XCTAssertEqual(result.traverseTicks, 2_048)
        XCTAssertEqual(result.workers, StreamingBenchmark.workerCount)
    }

    func testReplayDigestsEqualEveryTick() throws {
        try skipUnlessSlowTier()
        var first: [UInt64] = []
        let single = try StreamedWorldReplayTests.runScript(workers: 1) { _, world, _ in
            first.append(world.snapshot.digest)
        }
        var second: [UInt64] = []
        let parallel = try StreamedWorldReplayTests.runScript(workers: 4) { _, world, _ in
            second.append(world.snapshot.digest)
        }
        XCTAssertEqual(single.workerCount, 1)
        XCTAssertEqual(parallel.workerCount, 4)
        XCTAssertEqual(first.count, StreamedWorldReplayTests.lastIndex + 1)
        XCTAssertEqual(first, second)
    }
}
