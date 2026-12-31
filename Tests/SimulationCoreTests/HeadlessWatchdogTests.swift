/// Watchdog tests for the CPU freeze bug: ensures simulation ticks terminate
/// and complete within budget, with no idle CPU spin.
@testable import SimulationCore
import Darwin
import WorldTestSupport
import XCTest

#if DEBUG
private let buildConfiguration = "debug"
#else
private let buildConfiguration = "release"
#endif

private enum WorkMeterError: Error, CustomStringConvertible {
    case rusageFailed(status: Int32, errno: Int32)
    case timebaseFailed(kern: kern_return_t)
    case threadClockZero
    case counterWentBackwards(String)
    case pauseWithoutResume

    var description: String {
        switch self {
        case let .rusageFailed(status, errno):
            return "proc_pid_rusage failed with status \(status), errno \(errno)"
        case let .timebaseFailed(kern):
            return "mach_timebase_info failed with \(kern)"
        case .threadClockZero:
            return "clock_gettime_nsec_np returned 0"
        case let .counterWentBackwards(counter):
            return "the \(counter) counter went backwards"
        case .pauseWithoutResume:
            return "WorkMeter paused without a matching resume"
        }
    }
}

/// Cumulative counters of this process, all threads.
private struct ProcessCounters {
    let cpuMachUnits: UInt64
    let instructions: UInt64
}

private func readProcessCounters() throws -> ProcessCounters {
    var info = rusage_info_v6()
    let status = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(getpid(), RUSAGE_INFO_V6, $0)
        }
    }
    guard status == 0 else { throw WorkMeterError.rusageFailed(status: status, errno: errno) }
    return ProcessCounters(
        cpuMachUnits: info.ri_user_time + info.ri_system_time,
        instructions: info.ri_instructions)
}

/// Sums instructions retired, process CPU time and thread CPU time over the
/// segments between `resume` and `pause`.
private final class WorkMeter {
    private(set) var instructions: UInt64 = 0
    private(set) var processCPUMachUnits: UInt64 = 0
    private(set) var threadCPUNanos: UInt64 = 0
    private let timebase: mach_timebase_info_data_t
    private var start: (counters: ProcessCounters, threadNanos: UInt64)?

    init() throws {
        var info = mach_timebase_info_data_t()
        let status = mach_timebase_info(&info)
        guard status == KERN_SUCCESS else { throw WorkMeterError.timebaseFailed(kern: status) }
        timebase = info
    }

    var processCPUNanos: Double {
        Double(processCPUMachUnits) * Double(timebase.numer) / Double(timebase.denom)
    }

    func resume() throws {
        let counters = try readProcessCounters()
        start = (counters, try readThreadNanos())
    }

    func pause() throws {
        let threadNanos = try readThreadNanos()
        let counters = try readProcessCounters()
        guard let start else { throw WorkMeterError.pauseWithoutResume }
        threadCPUNanos += try delta(from: start.threadNanos, to: threadNanos, "thread CPU")
        processCPUMachUnits += try delta(
            from: start.counters.cpuMachUnits, to: counters.cpuMachUnits, "process CPU")
        instructions += try delta(
            from: start.counters.instructions, to: counters.instructions, "instructions")
        self.start = nil
    }

    private func readThreadNanos() throws -> UInt64 {
        let nanos = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        guard nanos != 0 else { throw WorkMeterError.threadClockZero }
        return nanos
    }

    private func delta(from start: UInt64, to end: UInt64, _ counter: String) throws -> UInt64 {
        guard end >= start else { throw WorkMeterError.counterWentBackwards(counter) }
        return end - start
    }
}

/// Upper limit on the instructions retired by the timed ticks of one scene.
private struct InstructionBound {
    static let headroom: UInt64 = 2
    let scene: String
    /// Release-build count the limit is derived from.
    let basis: UInt64
    var limit: UInt64 { basis * Self.headroom }
}

private let instructionBasisToolchain =
    "Apple Swift 6.4.2 (swiftlang-6.4.2.1.9), arm64-apple-macosx27.2"

/// Runs both 10 000-tick tests and prints their counts.
private let instructionReprintCommand =
    "NOIRPX_SLOW_TESTS=1 swift test -c release --scratch-path .build --filter 'HeadlessWatchdogTests/testTenThousandTicks'"

final class HeadlessWatchdogTests: XCTestCase {
    /// Instructions retired by ticks 2...10 000 of the fire-over-oil run,
    /// without the checkpoint reads.
    ///
    /// Basis: 264 151 785 420, measured in release (`swift test -c release`)
    /// on the tree of goal watchdog-cpu-bound-change, with Apple Swift 6.4.2
    /// (swiftlang-6.4.2.1.9), arm64-apple-macosx27.2, on Apple silicon with 4
    /// performance and 4 efficiency CPUs.
    private static let fireOverOilInstructions = InstructionBound(
        scene: "FireOverOil", basis: 264_151_785_420)

    /// Instructions retired by advances 1...10 000 of the idle cave, after
    /// world generation and without the checkpoint reads.
    ///
    /// Basis: 53 452 284 938, measured in release (`swift test -c release`)
    /// on the tree of goal watchdog-cpu-bound-change, with Apple Swift 6.4.2
    /// (swiftlang-6.4.2.1.9), arm64-apple-macosx27.2, on Apple silicon with 4
    /// performance and 4 efficiency CPUs.
    private static let idleCaveInstructions = InstructionBound(
        scene: "IdleCave", basis: 53_452_284_938)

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
    ///   - meter: Counts the timed ticks only, not tick 1 or the checkpoint reads.
    /// - Returns: Array of `CheckpointResult` for each checkpoint in order, plus
    ///   the max per-tick CPU (ms) and total CPU (ms) for the timed range.
    private func runFireOverOilScene(
        totalTicks: Int,
        checkpoints: Set<Int>,
        meter: WorkMeter? = nil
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
        try meter?.resume()
        for tick in 2...totalTicks {
            let tickStart = threadCpuTimeNanos()
            try sim.advance(activeChunks: activeChunks)
            let tickNs = threadCpuTimeNanos() - tickStart
            let tickMs = Double(tickNs) / 1_000_000.0
            maxTickMs = max(maxTickMs, tickMs)
            totalNs += tickNs

            if checkpoints.contains(tick) {
                try meter?.pause()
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
                try meter?.resume()
            }
        }
        try meter?.pause()

        let totalMs = Double(totalNs) / 1_000_000.0
        return (results, maxTickMs, totalMs)
    }

    // MARK: - Shared Idle-Cave Helper

    /// Result captured at a checkpoint tick for the idle-cave scene.
    private struct IdleCaveCheckpoint {
        let tick: Int
        let outcome: CaveRun.Outcome
        let currentTick: UInt64
        let tickMs: Double
    }

    /// Runs a whole-world idle cave (no input) for `totalTicks`, measuring
    /// per-tick thread CPU and capturing snapshots at `checkpoints`.
    ///
    /// Scene: 256×128 cave of the day's seed, character at spawn with no input.
    /// Uses `CaveRun` which advances the entire world each tick (no active-chunk limit).
    /// The run starts at tick 1 (after world generation), so after N advances the
    /// simulation tick is N+1.
    ///
    /// - Parameters:
    ///   - totalTicks: Number of ticks to advance.
    ///   - checkpoints: Tick numbers (1-indexed, number of advances) at which to capture state.
    ///   - meter: Counts the advances only, not world generation or the checkpoint reads.
    /// - Returns: Array of `IdleCaveCheckpoint` for each checkpoint, plus
    ///   the max per-tick CPU (ms) and total CPU (ms).
    private func runIdleCaveScene(
        totalTicks: Int,
        checkpoints: Set<Int>,
        meter: WorkMeter? = nil
    ) throws -> (results: [IdleCaveCheckpoint], maxTickMs: Double, totalMs: Double) {
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        var results: [IdleCaveCheckpoint] = []
        var maxTickMs: Double = 0
        var totalNs: UInt64 = 0

        try meter?.resume()
        for tick in 1...totalTicks {
            let tickStart = threadCpuTimeNanos()
            try run.advance(horizontal: 0, jump: false)
            let tickNs = threadCpuTimeNanos() - tickStart
            let tickMs = Double(tickNs) / 1_000_000.0
            maxTickMs = max(maxTickMs, tickMs)
            totalNs += tickNs

            if checkpoints.contains(tick) {
                try meter?.pause()
                results.append(IdleCaveCheckpoint(
                    tick: tick,
                    outcome: run.outcome,
                    currentTick: run.currentTick,
                    tickMs: tickMs))
                try meter?.resume()
            }

            if run.outcome != .playing { break }
        }
        try meter?.pause()

        let totalMs = Double(totalNs) / 1_000_000.0
        return (results, maxTickMs, totalMs)
    }

    // MARK: - Instruction Bound

    /// Fails when `count` is zero, and in release builds when it exceeds `bound`.
    private func assertInstructions(
        _ count: UInt64,
        within bound: InstructionBound,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        if count == 0 {
            XCTFail(
                "\(bound.scene): proc_pid_rusage reported 0 instructions retired; this host has no usable instruction counter and the watchdog has no CPU-time fallback",
                file: file, line: line)
            return
        }
        #if DEBUG
        print("\(bound.scene): instruction bound not asserted: it is calibrated in release, this is a debug build (count \(count))")
        #else
        XCTAssertLessThanOrEqual(
            count, bound.limit,
            "\(bound.scene): \(count) instructions retired, limit \(bound.limit), basis \(bound.basis) (\(instructionBasisToolchain)). Reprint the counts with: \(instructionReprintCommand). See docs/fire-oil-watchdog-baseline.md (Bound).",
            file: file, line: line)
        #endif
    }

    /// One line with the figures of a metered 10 000-tick run.
    private func instructionSummary(
        _ meter: WorkMeter,
        bound: InstructionBound,
        maxTickMs: Double,
        totalMs: Double
    ) -> String {
        let processOverThread = String(
            format: "%.4f", meter.processCPUNanos / Double(meter.threadCPUNanos))
        return "\(bound.scene): config=\(buildConfiguration) instructions=\(meter.instructions) bound=\(bound.limit) threadCPU=\(totalMs) ms processOverThread=\(processOverThread) maxTick=\(maxTickMs) ms"
    }

    // MARK: - Tests

    /// Short default-tier idle-cave run: 5,000 ticks of whole-world advance.
    /// Validates that the run is still playing, the tick count reached 5,000
    /// (simulation tick 5001), and per-tick thread-CPU stays within budget.
    /// Checkpoints at advances 1000, 2000, 3000, 4000, 5000.
    ///
    /// Measured locally (Release, M1): ~1.7 s total, max per-tick ~0.7 ms.
    /// The budget is asserted in release only: a debug build has no
    /// whole-module optimization and needs far more CPU time for the same
    /// ticks. Debug builds still check the outcome and the tick count.
    /// Budget: max per-tick ≤ 2 ms (catches runaway tick), total ≤ 4 s (internal CPU guard with CI margin; PLAN.md defines default-tier cap as 3 s).
    func testFiveThousandTicksIdleCaveCompletes() throws {
        let (results, maxTickMs, totalMs) = try runIdleCaveScene(
            totalTicks: 5_000,
            checkpoints: [1_000, 2_000, 3_000, 4_000, 5_000]
        )

        // Assert exactly five checkpoints were captured, proving 5,000 advances completed.
        XCTAssertEqual(results.count, 5, "exactly 5 checkpoints captured")

        // All checkpoints should show playing and the expected simulation tick (advance + 1).
        for r in results {
            XCTAssertEqual(r.outcome, .playing, "advance \(r.tick): outcome")
            XCTAssertEqual(r.currentTick, UInt64(r.tick + 1), "advance \(r.tick): currentTick")
        }

        // The final checkpoint must be at advance 5,000 with simulation tick 5001.
        let final = try XCTUnwrap(results.first(where: { $0.tick == 5_000 }), "final checkpoint at advance 5000 missing")
        XCTAssertEqual(final.currentTick, 5001, "simulation tick after 5,000 advances")

        #if DEBUG
        print("IdleCaveShort: CPU budget not asserted: it is calibrated in release, this is a debug build")
        #else
        // Per-tick budget: every timed tick must be ≤ 2 ms.
        XCTAssertLessThanOrEqual(maxTickMs, 2, "max per-tick CPU ≤ 2 ms")

        // Total budget for 5,000 ticks: ≤ 4,000 ms (default-tier cap with CI variance margin).
        XCTAssertLessThanOrEqual(totalMs, 4_000, "total CPU (5,000 ticks) ≤ 4 s")
        #endif

        // Print summary.
        print("IdleCaveShort: outcome=\(final.outcome) tick=\(final.currentTick) maxTick=\(maxTickMs) ms total=\(totalMs) ms")
    }

    /// Slow-tier 10,000-tick idle-cave run. Validates long-run stability at
    /// advances 1000, 5000 and 10000 and bounds the instructions retired by
    /// the advances. CPU time is printed, not asserted.
    func testTenThousandTicksIdleCaveCompletes() throws {
        try skipUnlessSlowTier()

        let meter = try WorkMeter()
        let (results, maxTickMs, totalMs) = try runIdleCaveScene(
            totalTicks: 10_000,
            checkpoints: [1_000, 5_000, 10_000],
            meter: meter
        )

        XCTAssertEqual(results.map(\.tick), [1_000, 5_000, 10_000], "all 3 checkpoints captured")
        for r in results {
            XCTAssertEqual(r.outcome, .playing, "advance \(r.tick): outcome")
            XCTAssertEqual(r.currentTick, UInt64(r.tick + 1), "advance \(r.tick): currentTick")
        }

        let bound = Self.idleCaveInstructions
        print(instructionSummary(meter, bound: bound, maxTickMs: maxTickMs, totalMs: totalMs))
        assertInstructions(meter.instructions, within: bound)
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
    /// at ticks 50, 100 and every 1000th tick and bounds the instructions
    /// retired by ticks 2...10000. CPU time is printed, not asserted.
    func testTenThousandTicksFireOverOilCompletes() throws {
        try skipUnlessSlowTier()

        var checkpoints: Set<Int> = [50, 100]
        for t in stride(from: 1_000, through: 10_000, by: 1_000) {
            checkpoints.insert(t)
        }

        let meter = try WorkMeter()
        let (results, maxTickMs, totalMs) = try runFireOverOilScene(
            totalTicks: 10_000,
            checkpoints: checkpoints,
            meter: meter
        )

        XCTAssertEqual(results.map(\.tick), checkpoints.sorted(), "all 12 checkpoints captured")

        // All checkpoints should show 1600 oil, 0 fire, 1600 occupied.
        for r in results {
            XCTAssertEqual(r.occupied, 1600, "tick \(r.tick): occupied count")
            XCTAssertEqual(r.oil, 1600, "tick \(r.tick): oil count")
            XCTAssertEqual(r.fire, 0, "tick \(r.tick): fire count")
        }

        let bound = Self.fireOverOilInstructions
        print(instructionSummary(meter, bound: bound, maxTickMs: maxTickMs, totalMs: totalMs))
        assertInstructions(meter.instructions, within: bound)
    }
}
