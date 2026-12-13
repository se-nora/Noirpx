/// `TickCommandQueue.drain` runs every tick, so a call with nothing due must not
/// allocate. Counted with SimBenchmark's heap-allocation meter.
import XCTest
import GamePresentation
@testable import SimBenchmark

final class TickCommandQueueAllocationTests: XCTestCase {
    func testDrainingAnEmptyQueueDoesNotAllocate() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        var queue = TickCommandQueue<Int>()
        // One uncounted call first, so one-time type metadata is not counted.
        var drained = queue.drain(upToTick: 5)

        let counted = try meter.count { drained = queue.drain(upToTick: 5) }

        XCTAssertEqual(counted.callingThread, 0)
        XCTAssertEqual(drained, [])
        XCTAssertTrue(queue.isEmpty)
    }

    func testDrainingOnlyFutureCommandsDoesNotAllocate() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        var queue = TickCommandQueue<Int>()
        for command in [1, 2, 3] {
            queue.enqueue(command, targetTick: 10)
        }
        // One uncounted call first, so one-time type metadata is not counted.
        var drained = queue.drain(upToTick: 5)

        let counted = try meter.count { drained = queue.drain(upToTick: 5) }

        XCTAssertEqual(counted.callingThread, 0)
        XCTAssertEqual(drained, [])
        XCTAssertEqual(queue.count, 3)
        XCTAssertEqual(queue.drain(upToTick: 10), [1, 2, 3], "a command is due at its target tick")
    }

    func testMixedDueAndFutureCommandsDrainInEnqueueOrder() {
        var queue = TickCommandQueue<String>()
        queue.enqueue("first-due", targetTick: 3)
        queue.enqueue("first-future", targetTick: 9)
        queue.enqueue("second-due", targetTick: 1)
        queue.enqueue("second-future", targetTick: 7)
        queue.enqueue("third-due", targetTick: 2)

        XCTAssertEqual(queue.drain(upToTick: 3), ["first-due", "second-due", "third-due"])
        XCTAssertEqual(queue.count, 2)
        XCTAssertEqual(queue.drain(upToTick: 9), ["first-future", "second-future"])
        XCTAssertTrue(queue.isEmpty)
    }
}
