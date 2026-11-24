/// Quick idle cave benchmark to verify p95 tick ≤ 8 ms.
@testable import SimulationCore
import Darwin
import GamePresentation
import XCTest

final class IdleCaveBenchTests: XCTestCase {
    /// Returns CPU time for the current thread. Uses CLOCK_THREAD_CPUTIME_ID
    /// (not CLOCK_PROCESS_CPUTIME_ID) because we measure per-tick CPU cost on
    /// the calling thread, which avoids noise from other threads and matches
    /// the single-threaded simulation advance path.
    private func threadCpuTimeNanos() -> UInt64 {
        let ns = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        if ns == 0 { fatalError("clock_gettime_nsec_np returned 0") }
        return ns
    }
    func testIdleCavePerformance() throws {
        var run = try CaveRun(seed: 1, width: 256, height: 128)
        let center = run.character.cameraCenter
        guard let vp = FixtureViewport(drawableWidth: 480, drawableHeight: 270,
                                       center: center, longEdgeCells: 200) else {
            throw XCTSkip("viewport creation failed")
        }

        var samples: [UInt64] = []
        for _ in 0..<600 {
            let start = threadCpuTimeNanos()
            try run.advance(horizontal: 0, jump: false, activeChunks: vp.activeChunks)
            let elapsed = threadCpuTimeNanos() - start
            samples.append(elapsed / 1_000)
        }
        samples.sort()
        let p50 = samples[samples.count / 2]
        let p95 = samples[Int(Double(samples.count) * 0.95)]
        let max = samples.last!
        print("IdleCave: P50=\(p50)µs P95=\(p95)µs MAX=\(max)µs")
        XCTAssertLessThanOrEqual(p95, 8_000, "p95 tick should be ≤ 8 ms")
    }
}