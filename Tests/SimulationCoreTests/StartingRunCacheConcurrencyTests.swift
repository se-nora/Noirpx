/// Threads that take runs from one `StartingRunCache` and play them at the same
/// time. `scripts/phased-replay-gate.sh --tsan` runs this class under
/// ThreadSanitizer and counts its test functions in this file.
import Dispatch
import Foundation
@testable import SimulationCore
import Synchronization
import WorldTestSupport
import XCTest

/// Runs `body` on `count` threads at once and returns when all have finished.
/// Threads rather than `concurrentPerform`, which may use fewer than `count`.
func performOnThreads(_ count: Int, _ body: @escaping @Sendable (Int) -> Void) {
    let start = DispatchSemaphore(value: 0)
    let finished = DispatchGroup()
    for index in 0..<count {
        finished.enter()
        let thread = Thread {
            start.wait()
            body(index)
            finished.leave()
        }
        thread.stackSize = 8 << 20
        thread.start()
    }
    for _ in 0..<count { start.signal() }
    finished.wait()
}

final class StartingRunCacheConcurrencyTests: XCTestCase {
    private static let seeds = DailyWorld.seeds

    private struct Request: Sendable {
        let seed: UInt64
        let workers: Int

        func run(from cache: StartingRunCache) throws -> CaveRun {
            try cache.run(seed: seed, width: 256, height: 128, schedule: .phased(workers: workers))
        }

        func generate() throws -> CaveRun {
            try CaveRun(seed: seed, width: 256, height: 128, schedule: .phased(workers: workers))
        }
    }

    /// The digests of a run's snapshot when it is taken and of the session
    /// after 60 ticks.
    private struct Outcome: Equatable, Sendable {
        let start: UInt64
        let end: UInt64

        init(playing run: CaveRun) throws {
            var run = run
            start = run.simulation.snapshot.digest
            for tick in 0..<60 {
                try run.advance(input: CharacterInput(horizontal: tick < 30 ? 1 : -1, jump: tick.isMultiple(of: 20)))
            }
            end = run.sessionDigest
        }
    }

    private static let threadCount = 8
    private static let requests = [Request(seed: seeds[0], workers: 1), Request(seed: seeds[1], workers: 2),
                                   Request(seed: seeds[2], workers: 1)]

    /// Each thread plays `rounds` runs, starting at a different request, and
    /// every one must match the run generated without a cache.
    private func assertThreadsMatchGeneratedRuns(_ cache: StartingRunCache, _ requests: [Request], rounds: Int,
                                                 file: StaticString = #filePath, line: UInt = #line) throws {
        let expected = try requests.map { try Outcome(playing: $0.generate()) }
        let matches = Mutex(0)
        let mismatches = Mutex<[String]>([])
        performOnThreads(Self.threadCount) { thread in
            for round in 0..<rounds {
                let index = (thread + round) % requests.count
                do {
                    let outcome = try Outcome(playing: requests[index].run(from: cache))
                    if outcome == expected[index] {
                        matches.withLock { $0 += 1 }
                    } else {
                        mismatches.withLock { $0.append("thread \(thread) round \(round): \(outcome)") }
                    }
                } catch {
                    mismatches.withLock { $0.append("thread \(thread) round \(round): \(error)") }
                }
            }
        }
        XCTAssertEqual(mismatches.withLock { $0 }, [], file: file, line: line)
        XCTAssertEqual(matches.withLock { $0 }, Self.threadCount * rounds, file: file, line: line)
    }

    /// Three inputs in a cache of two: hits, misses and evictions overlap.
    func testThreadsPlayCorrectRunsWhileEntriesAreEvicted() throws {
        try assertThreadsMatchGeneratedRuns(StartingRunCache(capacity: 2), Self.requests, rounds: 3)
    }

    /// Every thread holds a copy of one of two stored runs, so the copies share
    /// their unwritten cell buffers across threads.
    func testThreadsPlayCopiesOfTheSameStoredRuns() throws {
        let cache = StartingRunCache(capacity: 2)
        let requests = Array(Self.requests.prefix(2))
        let stored = try requests.map { try $0.run(from: cache) }
        try assertThreadsMatchGeneratedRuns(cache, requests, rounds: 2)
        for (request, run) in zip(requests, stored) {
            XCTAssertTrue(try request.run(from: cache).isCopy(of: run), "every request was a hit")
        }
    }
}
