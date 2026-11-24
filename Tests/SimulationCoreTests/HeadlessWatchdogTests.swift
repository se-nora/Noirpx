/// Watchdog tests for the CPU freeze bug: ensures simulation ticks terminate
/// and complete within budget, with no idle CPU spin.
@testable import SimulationCore
import Darwin
import XCTest

final class HeadlessWatchdogTests: XCTestCase {
    /// Returns CPU time for the current thread. Uses CLOCK_THREAD_CPUTIME_ID
    /// (not CLOCK_PROCESS_CPUTIME_ID) because we measure per-tick CPU cost on
    /// the calling thread, which avoids noise from other threads and matches
    /// the single-threaded simulation advance path.
    private func threadCpuTimeNanos() -> UInt64 {
        let ns = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        if ns == 0 { fatalError("clock_gettime_nsec_np returned 0") }
        return ns
    }
    /// 10,000-tick headless run on an idle cave (no input) must complete in
    /// under 45 seconds. This catches non-terminating tick loops and runaway
    /// active-cell growth. CPU-time measurement is ~contention-proof; budget
    /// includes headroom for parallel CI resource contention.
    func testTenThousandTicksIdleCaveCompletes() throws {
        var run = try CaveRun(seed: 1, width: 256, height: 128)

        let start = threadCpuTimeNanos()
        for _ in 1...10_000 where run.outcome == .playing {
            try run.advance(horizontal: 0, jump: false)
        }
        let elapsedNs = threadCpuTimeNanos() - start
        let elapsedMs = Double(elapsedNs) / 1_000_000.0
        print("IdleCave: ticks completed, \(elapsedMs) ms (avg \(elapsedMs / 10_000.0) ms/tick)")
        XCTAssertLessThan(elapsedMs, 45_000, "10,000 ticks should complete in < 45 s")
    }

    /// Fire over oil: fire spreads through oil and burns out. After burnout,
    /// ticks must remain fast (no CPU spin when idle). 10,000 ticks must
    /// complete in under 45 seconds.
    func testTenThousandTicksFireOverOilCompletes() throws {
        var sim = Simulation(seed: 1003)
        let xRange = -25...24
        for y in -32..<0 {
            for x in xRange {
                try sim.enqueue(SimulationCommand(
                    tick: 1, position: CellPosition(x: x, y: y), material: .oil))
            }
        }
        for x in xRange {
            try sim.enqueue(SimulationCommand(
                tick: 1, position: CellPosition(x: x, y: 0), material: .fire))
        }
        try sim.advance() // tick 1

        let activeChunks = ChunkRegion(x: -4...3, y: -3...1)
        let start = threadCpuTimeNanos()
        for _ in 2...10_000 {
            try sim.advance(activeChunks: activeChunks)
        }
        let elapsedNs = threadCpuTimeNanos() - start
        let elapsedMs = Double(elapsedNs) / 1_000_000.0
        print("FireOverOil: \(elapsedMs) ms (avg \(elapsedMs / 10_000.0) ms/tick)")
        XCTAssertLessThan(elapsedMs, 45_000, "10,000 ticks should complete in < 45 s")
    }
}