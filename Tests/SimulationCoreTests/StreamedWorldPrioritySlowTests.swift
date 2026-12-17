import XCTest
@testable import SimBenchmark
@testable import SimulationCore

/// Slow tier (NOIRPX_SLOW_TESTS=1) for the priority-driven streamed world: the
/// replay script on 1 and 4 workers compared by digest on every tick, and the full
/// `--streaming-priority` descent. A failure here is answered with a change,
/// not a rerun.
final class StreamedWorldPrioritySlowTests: XCTestCase {
    func testPriorityReplayDigestsEqualEveryTick() throws {
        try skipUnlessSlowTier()
        var first: [UInt64] = []
        let single = try StreamedWorldPriorityReplayTests.runScript(workers: 1) { _, world, _ in
            first.append(world.snapshot.digest)
        }
        var second: [UInt64] = []
        let parallel = try StreamedWorldPriorityReplayTests.runScript(workers: 4) { _, world, _ in
            second.append(world.snapshot.digest)
        }
        XCTAssertEqual(single.workerCount, 1)
        XCTAssertEqual(parallel.workerCount, 4)
        XCTAssertEqual(first.count, StreamedWorldPriorityReplayTests.lastIndex + 1)
        XCTAssertEqual(first, second)
    }

    /// `P95` is judged in instructions retired per tick
    /// (`STREAMING_PRIORITY_TICK_WORK`); wall-clock tick times are printed for
    /// information only.
    func testFullPriorityDescentPasses() throws {
        try skipUnlessSlowTier()
        let result = try StreamingPriorityBenchmark.run()
        for line in result.lines {
            print(line)
        }
        XCTAssertEqual(result.totalTicks, 4_096)
        XCTAssertEqual(result.failures, [], result.lines.joined(separator: "\n"))
    }
}
