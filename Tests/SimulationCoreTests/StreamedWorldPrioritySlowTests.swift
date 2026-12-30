import XCTest
@testable import SimBenchmark
@testable import SimulationCore

/// Slow tier (NOIRPX_SLOW_TESTS=1) for the priority-driven streamed world: the
/// full `--streaming-priority` descent. A failure here is answered with a change,
/// not a rerun.
final class StreamedWorldPrioritySlowTests: XCTestCase {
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
