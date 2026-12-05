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

    // MARK: - Shared Fire-over-Oil Helper

    /// Result captured at a checkpoint tick.
    private struct CheckpointResult {
        let tick: Int
        let occupied: Int
        let oil: Int
        let fire: Int
        let tickMs: Double
    }

    /// Runs the fire-over-oil scene for `totalTicks`, measuring per-tick CPU
    /// and capturing snapshots at `checkpoints` (1-indexed tick numbers).
    ///
    /// Scene: 50×2 oil cells at y=-32..-1, 50 fire cells at y=0 (tick 1).
    /// Oil falls on tick 1 before fire can spread; all 50 fire cells expire
    /// at tick 32; from then on exactly 1600 occupied oil cells that keep
    /// moving. Fire never ignites the oil and ticks are not idle.
    ///
    /// - Parameters:
    ///   - totalTicks: Number of ticks to advance after the initial tick-1 setup.
    ///   - checkpoints: Tick numbers (1-indexed, inclusive) at which to capture counts.
    /// - Returns: Array of `CheckpointResult` for each checkpoint in order, plus
    ///   the max per-tick CPU (ms) and total CPU (ms) for the timed range.
    private func runFireOverOilScene(
        totalTicks: Int,
        checkpoints: Set<Int>
    ) throws -> (results: [CheckpointResult], maxTickMs: Double, totalMs: Double) {
        var sim = Simulation(seed: 1003)
        let xRange = -25...24
        // Oil: 50 columns × 32 rows = 1600 cells at y=-32..-1
        for y in -32..<0 {
            for x in xRange {
                try sim.enqueue(SimulationCommand(
                    tick: 1, position: CellPosition(x: x, y: y), material: .oil))
            }
        }
        // Fire: 50 cells at y=0 on tick 1
        for x in xRange {
            try sim.enqueue(SimulationCommand(
                tick: 1, position: CellPosition(x: x, y: 0), material: .fire))
        }
        try sim.advance() // tick 1: oil placed, fire placed, oil starts falling

        let activeChunks = ChunkRegion(x: -4...3, y: -3...1)
        var results: [CheckpointResult] = []
        var maxTickMs: Double = 0
        var totalNs: UInt64 = 0

        // Ticks 2..totalTicks are timed; tick 1 is setup.
        for tick in 2...totalTicks {
            let tickStart = threadCpuTimeNanos()
            try sim.advance(activeChunks: activeChunks)
            let tickNs = threadCpuTimeNanos() - tickStart
            let tickMs = Double(tickNs) / 1_000_000.0
            maxTickMs = max(maxTickMs, tickMs)
            totalNs += tickNs

            if checkpoints.contains(tick) {
                let snap = sim.snapshot
                var occupied = 0
                var oil = 0
                var fire = 0
                for chunk in snap.fullChunks {
                    for cell in chunk.cells {
                        if cell != .empty { occupied += 1 }
                        if cell == .oil { oil += 1 }
                        if cell == .fire { fire += 1 }
                    }
                }
                results.append(CheckpointResult(
                    tick: tick, occupied: occupied, oil: oil, fire: fire, tickMs: tickMs))
            }
        }

        let totalMs = Double(totalNs) / 1_000_000.0
        return (results, maxTickMs, totalMs)
    }

    // MARK: - Tests

    /// 10,000-tick headless run on an idle cave (no input) must complete in
    /// under 45 seconds. This catches non-terminating tick loops and runaway
    /// active-cell growth. CPU-time measurement is ~contention-proof; budget
    /// includes headroom for parallel CI resource contention.
    ///
    /// Note: This test remains in the default tier with a 45 s assertion.
    /// Moving it to the slow tier is tracked by separate goal
    /// `watchdog-idle-cave-default-tier`.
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

    /// Short default-tier sanity run: 100 ticks of fire-over-oil.
    /// Validates that oil survives, fire burns out, and per-tick CPU stays low.
    /// Checkpoints at ticks 50 and 100.
    func testFireOverOilShortRunKeepsOilAndTickCost() throws {
        let (results, maxTickMs, totalMs) = try runFireOverOilScene(
            totalTicks: 100,
            checkpoints: [50, 100]
        )

        // Both checkpoints should show 1600 oil, 0 fire, 1600 occupied.
        for r in results {
            XCTAssertEqual(r.occupied, 1600, "tick \(r.tick): occupied count")
            XCTAssertEqual(r.oil, 1600, "tick \(r.tick): oil count")
            XCTAssertEqual(r.fire, 0, "tick \(r.tick): fire count")
        }

        // Per-tick budget: every timed tick (2..100) must be ≤ 250 ms.
        XCTAssertLessThanOrEqual(maxTickMs, 250, "max per-tick CPU ≤ 250 ms")
        // Total budget for 99 timed ticks: ≤ 3000 ms.
        XCTAssertLessThanOrEqual(totalMs, 3_000, "total CPU (ticks 2..100) ≤ 3 s")

        // Print summary using explicit tick-100 lookup (not hard index).
        if let r100 = results.first(where: { $0.tick == 100 }) {
            print("FireOverOilShort: occupied=\(r100.occupied) oil=\(r100.oil) fire=\(r100.fire) maxTick=\(maxTickMs) ms total=\(totalMs) ms")
        }
    }

    /// Slow-tier 10,000-tick fire-over-oil run. Validates long-run stability
    /// and prints average/max tick CPU. Checkpoints at ticks 50, 100, and
    /// every 1000th tick. Retains the 45 s total-CPU assertion for baseline
    /// compatibility (the original test divided 9,999 timed samples by 10,000.0).
    func testTenThousandTicksFireOverOilCompletes() throws {
        try skipUnlessSlowTier()

        var checkpoints: Set<Int> = [50, 100]
        for t in stride(from: 1_000, through: 10_000, by: 1_000) {
            checkpoints.insert(t)
        }

        let (results, maxTickMs, totalMs) = try runFireOverOilScene(
            totalTicks: 10_000,
            checkpoints: checkpoints
        )

        // All checkpoints should show 1600 oil, 0 fire, 1600 occupied.
        for r in results {
            XCTAssertEqual(r.occupied, 1600, "tick \(r.tick): occupied count")
            XCTAssertEqual(r.oil, 1600, "tick \(r.tick): oil count")
            XCTAssertEqual(r.fire, 0, "tick \(r.tick): fire count")
        }

        // Print summary matching original baseline format (avg = totalMs / 10_000.0).
        print("FireOverOil: \(totalMs) ms (avg \(totalMs / 10_000.0) ms/tick) maxTick=\(maxTickMs) ms")

        // 45 s total-CPU bound (same as original test).
        XCTAssertLessThan(totalMs, 45_000, "10,000 ticks should complete in < 45 s")
    }
}
