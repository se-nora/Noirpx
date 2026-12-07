import XCTest
@testable import SimBenchmark
@testable import SimulationCore

/// Slow tier (NOIRPX_SLOW_TESTS=1) for the priority-driven streamed world: the
/// replay script compared by digest on every tick, and the full
/// `--streaming-priority` descent. A failure here is answered with a change,
/// not a rerun.
final class StreamedWorldPrioritySlowTests: XCTestCase {
    func testPriorityReplayDigestsEqualEveryTick() throws {
        try skipUnlessSlowTier()
        var first: [UInt64] = []
        _ = try StreamedWorldPriorityReplayTests.runScript { _, world, _ in first.append(world.snapshot.digest) }
        var second: [UInt64] = []
        _ = try StreamedWorldPriorityReplayTests.runScript { _, world, _ in second.append(world.snapshot.digest) }
        XCTAssertEqual(first.count, StreamedWorldPriorityReplayTests.lastIndex + 1)
        XCTAssertEqual(first, second)
    }

    func testFullPriorityDescentPasses() throws {
        try skipUnlessSlowTier()
        let result = try StreamingPriorityBenchmark.run()
        for line in result.lines {
            print(line)
        }
        XCTAssertEqual(result.totalTicks, 4_096)
        XCTAssertEqual(result.failures, [])
    }
}
