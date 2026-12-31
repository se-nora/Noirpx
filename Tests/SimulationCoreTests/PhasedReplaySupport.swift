/// Shared support for the phased-schedule replay tests: per-tick traces, their
/// digest, and the worker-count agreement check against `GoldenDigests.phasedTable`.
@testable import SimulationCore
import Foundation
import XCTest

extension CaveSpawnTemplate {
    /// Steps left from the spawn until the whole body is over the shaft, clear of the pad.
    static let walkOffSteps = bodyLeft + bodyWidth - (shaftLeft + shaftWidth)
}

/// Per-tick observations of one replay: one row of words per advanced tick, in order.
typealias ReplayTrace = [[UInt64]]

/// Worker counts every phased replay runs under.
let phasedReplayWorkerCounts = [1, 2, 4]

/// Word FNV-1a over a trace: hash starts at 0xcbf29ce484222325; for each row in
/// order, each word in order: hash = (hash ^ word) &* 0x100000001b3.
func replayTraceDigest(_ trace: ReplayTrace) -> UInt64 {
    var hash: UInt64 = 0xcbf29ce484222325
    for row in trace {
        for word in row {
            hash = (hash ^ word) &* 0x100000001b3
        }
    }
    return hash
}

/// Index of the first differing row. For a length mismatch with an equal
/// prefix this is the shorter count. `nil` when the traces are equal.
func firstDivergentRow(_ a: ReplayTrace, _ b: ReplayTrace) -> Int? {
    for index in 0..<min(a.count, b.count) where a[index] != b[index] {
        return index
    }
    return a.count == b.count ? nil : min(a.count, b.count)
}

/// Encodes a signed value as its two's-complement bit pattern.
func replayWord(_ value: Int) -> UInt64 {
    UInt64(bitPattern: Int64(value))
}

/// Writes one whole line to standard output so it stays intact in a merged log.
func writeEvidenceLine(_ text: String) {
    FileHandle.standardOutput.write(Data((text + "\n").utf8))
}

/// Runs `replay` under `.phased(workers:)` for every worker count, requires the
/// traces to be identical, and compares the trace digest with
/// `GoldenDigests.phasedTable[key]`.
/// - Parameters:
///   - key: The `GoldenDigests.phasedTable` key (`<Class>/<method>`).
///   - minimumRows: The least number of rows the workers-1 trace must have.
///   - replay: Runs one complete replay under the given schedule and returns its trace.
func assertPhasedReplayAgrees(
    key: String,
    minimumRows: Int = 1,
    file: StaticString = #filePath,
    line: UInt = #line,
    _ replay: (SimulationSchedule) throws -> ReplayTrace
) throws {
    var first: ReplayTrace = []
    for workers in phasedReplayWorkerCounts {
        let trace = try replay(try .phased(workers: workers))
        let digest = replayTraceDigest(trace)
        writeEvidenceLine("phased-replay \(key) workers \(workers) rows \(trace.count) trace 0x\(hex16(digest))")
        if workers == phasedReplayWorkerCounts[0] {
            first = trace
            guard !first.isEmpty else {
                XCTFail("\(key): workers \(workers) trace is empty", file: file, line: line)
                return
            }
            guard first.count >= minimumRows else {
                XCTFail("\(key): workers \(workers) trace has \(first.count) rows, fewer than \(minimumRows)",
                        file: file, line: line)
                return
            }
        } else if let row = firstDivergentRow(first, trace) {
            XCTFail("\(key): workers \(workers) diverge from workers \(phasedReplayWorkerCounts[0]) at row \(row) (rows \(first.count) vs \(trace.count))",
                    file: file, line: line)
            return
        }
    }
    let observed = replayTraceDigest(first)
    guard let pinned = GoldenDigests.phasedTable[key] else {
        XCTFail("\(key) missing from GoldenDigests.phasedTable; observed 0x\(hex16(observed))", file: file, line: line)
        return
    }
    XCTAssertEqual(observed, pinned,
                   "\(key): observed 0x\(hex16(observed)) but GoldenDigests.phasedTable pins 0x\(hex16(pinned))",
                   file: file, line: line)
}

/// Requires a trace recorded under the default schedule to match the phased
/// twin's pin: the default runs the phased pass on one worker, so both replays
/// observe the same world.
/// - Parameters:
///   - key: The phased twin's `GoldenDigests.phasedTable` key (`<Class>/<method>`).
///   - trace: The default-schedule trace, shaped row for row like the twin's.
func assertDefaultTraceMatchesPhasedTable(
    key: String,
    trace: ReplayTrace,
    file: StaticString = #filePath,
    line: UInt = #line
) {
    let observed = replayTraceDigest(trace)
    guard let pinned = GoldenDigests.phasedTable[key] else {
        XCTFail("\(key) missing from GoldenDigests.phasedTable; observed 0x\(hex16(observed))", file: file, line: line)
        return
    }
    XCTAssertEqual(observed, pinned,
                   "\(key): default-schedule trace 0x\(hex16(observed)) but GoldenDigests.phasedTable pins 0x\(hex16(pinned))",
                   file: file, line: line)
}

/// Rebuilds `simulation` under `schedule` through the Cave Run save. The save
/// drops motion state, so this is valid only before the first advance.
func transplantBeforeFirstTick(_ simulation: Simulation, to schedule: SimulationSchedule) throws -> Simulation {
    struct NotBeforeFirstTick: Error {
        let tick: UInt64
    }
    guard simulation.currentTick == 0 else { throw NotBeforeFirstTick(tick: simulation.currentTick) }
    let bytes = try simulation.encodedCaveRun(
        digest: simulation.snapshot.digest,
        characterPosition: CellPosition(x: 0, y: 0),
        characterGrounded: false,
        characterVerticalVelocity: 0,
        characterVerticalRemainder: 0
    )
    var transplanted = Simulation(seed: 0, worldRect: simulation.worldRect, schedule: schedule)
    try transplanted.loadCaveRun(from: bytes)
    return transplanted
}

private func hex16(_ value: UInt64) -> String {
    let digits = String(value, radix: 16)
    return String(repeating: "0", count: 16 - digits.count) + digits
}

final class PhasedReplaySupportTests: XCTestCase {
    func testTraceDigestIsWordFNV1a() {
        XCTAssertEqual(replayTraceDigest([]), 0xcbf29ce484222325)
        XCTAssertEqual(replayTraceDigest([[1]]), 0xaf63bc4c8601b62c)
    }

    func testFirstDivergentRowReportsIndexOrShorterLength() {
        XCTAssertNil(firstDivergentRow([[1], [2]], [[1], [2]]))
        XCTAssertEqual(firstDivergentRow([[1], [2]], [[1], [3]]), 1)
        XCTAssertEqual(firstDivergentRow([[1]], [[1], [2]]), 1)
    }
}
