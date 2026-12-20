/// Unit tests for SimBenchmark's heap-allocation meter: exact counts on the
/// calling thread, other threads, installation and removal of the hook.
import Dispatch
import Foundation
import XCTest
@testable import SimBenchmark

/// Holds what a counted closure allocates, so the optimizer cannot drop the
/// allocations; the tests read it back after the window.
private final class AllocationSink: @unchecked Sendable {
    var arrays: [[UInt8]] = []
    var raw: UnsafeMutableRawPointer?

    init(capacity: Int) {
        arrays.reserveCapacity(capacity)
    }

    /// Appends `count` freshly allocated arrays whose bytes depend on `seed`.
    /// Counted code uses `while`, never `for`-in (see `CalibrationSink.fill`).
    func makeArrays(_ count: Int, seed: Int) {
        var index = 0
        while index < count {
            arrays.append([UInt8](repeating: UInt8(truncatingIfNeeded: seed &+ index), count: 32))
            index += 1
        }
    }

    /// The byte sum of every array, then frees them (outside a window).
    func drain() -> Int {
        let sum = arrays.reduce(0) { total, array in total + array.reduce(0) { $0 + Int($1) } }
        arrays.removeAll(keepingCapacity: true)
        return sum
    }
}

/// One worker thread's arrays in `testCountsAllocationsOnOtherThreads`.
private final class ThreadSink: @unchecked Sendable {
    var warmUp: [[UInt8]] = []
    var counted: [[UInt8]] = []

    init(capacity: Int) {
        warmUp.reserveCapacity(capacity)
        counted.reserveCapacity(capacity)
    }
}

final class AllocationMeterTests: XCTestCase {
    /// Allocations other threads of the test process (XCTest, the runtime) may
    /// make while a multi-threaded window is open. The window lasts as long as
    /// four threads take to build 250 small arrays each, well under a
    /// millisecond of work, so a handful of foreign allocations at most.
    private static let backgroundAllocationSlack: UInt64 = 16

    private func expectedSum(arrays count: Int, seed: Int) -> Int {
        (0..<count).reduce(0) { $0 + Int(UInt8(truncatingIfNeeded: seed &+ $1)) * 32 }
    }

    // Signal and wait helpers run inside counted windows: `while` loops with an
    // Int index only (see `CalibrationSink.fill`).
    private static func signalEach(_ semaphores: [DispatchSemaphore]) {
        var index = 0
        while index < semaphores.count {
            semaphores[index].signal()
            index += 1
        }
    }

    private static func signal(_ semaphore: DispatchSemaphore, times: Int) {
        var index = 0
        while index < times {
            semaphore.signal()
            index += 1
        }
    }

    private static func wait(on semaphore: DispatchSemaphore, times: Int) {
        var index = 0
        while index < times {
            semaphore.wait()
            index += 1
        }
    }

    func testCountsKnownArrayAllocationsExactly() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        for allocationCount in [1, 7, 100] {
            let sink = AllocationSink(capacity: allocationCount)
            sink.makeArrays(allocationCount, seed: allocationCount)
            XCTAssertEqual(sink.drain(), expectedSum(arrays: allocationCount, seed: allocationCount))

            let counted = try meter.count { sink.makeArrays(allocationCount, seed: allocationCount &+ 1) }

            XCTAssertEqual(sink.drain(), expectedSum(arrays: allocationCount, seed: allocationCount &+ 1))
            XCTAssertEqual(counted.callingThread, UInt64(allocationCount), "\(allocationCount) arrays")
        }
    }

    func testEmptyClosureCountsZero() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        _ = try meter.count {}

        let counted = try meter.count {}

        XCTAssertEqual(counted.callingThread, 0)
    }

    func testReallocCountsOneAndFreeCountsZero() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let sink = AllocationSink(capacity: 0)
        sink.raw = realloc(malloc(16), 4_096)
        free(sink.raw)
        sink.raw = nil

        let allocating = try meter.count {
            sink.raw = malloc(16)
            sink.raw = realloc(sink.raw, 4_096)
        }
        let rawAddress = try XCTUnwrap(sink.raw)
        rawAddress.storeBytes(of: 7, as: UInt8.self)
        XCTAssertEqual(rawAddress.load(as: UInt8.self), 7)
        let freeing = try meter.count {
            free(sink.raw)
            sink.raw = nil
        }

        XCTAssertEqual(allocating.callingThread, 2)
        XCTAssertEqual(freeing.callingThread, 0)
    }

    func testCountsRequestedBytes() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let sink = AllocationSink(capacity: 0)
        sink.raw = realloc(malloc(16), 4_096)
        free(sink.raw)
        sink.raw = nil

        let counted = try meter.count {
            sink.raw = malloc(100)
            sink.raw = realloc(sink.raw, 5_000)
        }
        free(sink.raw)

        XCTAssertEqual(counted.callingThread, 2)
        XCTAssertEqual(counted.bytes, 5_100)
    }

    func testChunkArrayCalibrationWatchesExactlyTheChunkArraySizes() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        var cells: [Int32] = []
        let uncalibrated = try meter.count { cells = [Int32](repeating: 1, count: 4_096) }
        XCTAssertEqual(uncalibrated.watchedAllocations, 0)

        try meter.verifyChunkArrayCalibration(cellCount: 4_096)
        let chunkArray = try meter.count { cells = [Int32](repeating: 2, count: 4_096) }
        XCTAssertEqual(cells.count, 4_096)
        XCTAssertEqual(chunkArray.watchedAllocations, 1)
        XCTAssertEqual(chunkArray.watchedBytes, chunkArray.bytes)
        XCTAssertGreaterThanOrEqual(chunkArray.watchedBytes, 16_384)

        var shorter: [Int32] = []
        var longer: [Int32] = []
        let nearMisses = try meter.count {
            shorter = [Int32](repeating: 3, count: 4_095)
            longer = [Int32](repeating: 4, count: 4_097)
        }
        XCTAssertEqual(shorter.count + longer.count, 8_192)
        XCTAssertEqual(nearMisses.callingThread, 2)
        XCTAssertEqual(nearMisses.watchedAllocations, 0)
        XCTAssertEqual(nearMisses.watchedBytes, 0)
    }

    func testFailedChunkArrayCalibrationWatchesNothing() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        try meter.verifyChunkArrayCalibration(cellCount: 4_096)

        XCTAssertThrowsError(try meter.verifyChunkArrayCalibration(cellCount: 0)) { error in
            guard case .chunkArrayCalibrationMismatch = error as? AllocationMeterError else {
                return XCTFail("unexpected error \(error)")
            }
        }
        var cells: [Int32] = []
        let counted = try meter.count { cells = [Int32](repeating: 1, count: 4_096) }
        XCTAssertEqual(cells.count, 4_096)
        XCTAssertEqual(counted.watchedAllocations, 0)
    }

    func testEventClassification() {
        for type: UInt32 in [2, 10, 74, 14] {
            XCTAssertTrue(AllocationMeter.countsEvent(type: type), "type \(type)")
        }
        for type: UInt32 in [12, 4, 16, 32, 0] {
            XCTAssertFalse(AllocationMeter.countsEvent(type: type), "type \(type)")
        }
    }

    func testCountsAllocationsOnOtherThreads() throws {
        let threadCount = 4
        let arraysPerThread = 250
        let meter = try AllocationMeter()
        defer { meter.remove() }

        let sinks = (0..<threadCount).map { _ in ThreadSink(capacity: arraysPerThread) }
        let goSignals = (0..<threadCount).map { _ in DispatchSemaphore(value: 0) }
        let ready = DispatchSemaphore(value: 0)
        let done = DispatchSemaphore(value: 0)
        let exitSignal = DispatchSemaphore(value: 0)
        let finished = DispatchSemaphore(value: 0)
        for index in 0..<threadCount {
            let sink = sinks[index]
            let go = goSignals[index]
            // Counted code uses `while`, never `for`-in (see `CalibrationSink.fill`).
            let thread = Thread {
                ready.signal()
                go.wait()
                var value = 0
                while value < arraysPerThread {
                    sink.warmUp.append([UInt8](repeating: UInt8(truncatingIfNeeded: index &+ value), count: 32))
                    value += 1
                }
                done.signal()
                go.wait()
                value = 0
                while value < arraysPerThread {
                    sink.counted.append([UInt8](repeating: UInt8(truncatingIfNeeded: index &+ value), count: 32))
                    value += 1
                }
                done.signal()
                exitSignal.wait()
                finished.signal()
            }
            thread.start()
        }
        Self.wait(on: ready, times: threadCount)
        Self.signalEach(goSignals)
        Self.wait(on: done, times: threadCount)

        let counted = try meter.count {
            Self.signalEach(goSignals)
            Self.wait(on: done, times: threadCount)
        }

        Self.signal(exitSignal, times: threadCount)
        Self.wait(on: finished, times: threadCount)
        for sink in sinks {
            XCTAssertEqual(sink.warmUp.count, arraysPerThread)
            XCTAssertEqual(sink.counted.count, arraysPerThread)
        }
        let expected = UInt64(threadCount * arraysPerThread)
        XCTAssertEqual(counted.callingThread, 0)
        XCTAssertGreaterThanOrEqual(counted.otherThreads, expected)
        XCTAssertLessThanOrEqual(counted.otherThreads, expected + Self.backgroundAllocationSlack)
        print("AllocationMeterTests: other-thread excess over \(expected) = \(counted.otherThreads - min(counted.otherThreads, expected))")
    }

    func testRecordedSizesTruncateAtCapacityWithoutAllocating() throws {
        let meter = try AllocationMeter(recordedSizeCapacity: 4)
        defer { meter.remove() }
        XCTAssertEqual(meter.recordedSizeCapacity, 4)
        let sink = AllocationSink(capacity: 7)
        sink.makeArrays(7, seed: 2)
        _ = sink.drain()

        let overflowing = try meter.count { sink.makeArrays(7, seed: 4) }

        XCTAssertEqual(sink.drain(), expectedSum(arrays: 7, seed: 4))
        XCTAssertEqual(overflowing.callingThread, 7, "the hook allocates nothing past the capacity")
        XCTAssertEqual(meter.recordedSizeCount, 4)
        XCTAssertTrue(meter.recordedSizesTruncated)
        let sizes = meter.recordedSizes
        XCTAssertEqual(sizes.count, 4)
        XCTAssertEqual(Set(sizes).count, 1, "sizes \(sizes)")
        XCTAssertGreaterThanOrEqual(sizes.first ?? 0, 32)

        let fitting = try meter.count { sink.makeArrays(3, seed: 6) }

        XCTAssertEqual(sink.drain(), expectedSum(arrays: 3, seed: 6))
        XCTAssertEqual(fitting.callingThread, 3)
        XCTAssertEqual(meter.recordedSizeCount, 3)
        XCTAssertFalse(meter.recordedSizesTruncated)
        XCTAssertEqual(meter.recordedSizes, Array(sizes.prefix(3)))
        XCTAssertEqual(try meter.count {}.callingThread, 0)
        XCTAssertNoThrow(try meter.verifyCalibration())
    }

    func testSecondMeterIsRejected() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }

        XCTAssertThrowsError(try AllocationMeter()) { error in
            XCTAssertEqual(error as? AllocationMeterError, .meterAlreadyActive)
        }
        XCTAssertEqual(try meter.count {}.callingThread, 0)
    }

    func testRemoveRestoresLoggerSlot() throws {
        let slot = try XCTUnwrap(mallocLoggerSlot())
        XCTAssertTrue(slot.pointee == nil)
        let meter = try AllocationMeter()
        XCTAssertFalse(slot.pointee == nil)

        meter.remove()
        XCTAssertTrue(slot.pointee == nil)
        meter.remove()
        XCTAssertTrue(slot.pointee == nil)
    }

    func testRemovedMeterDoesNotUninstallNewerMeter() throws {
        let slot = try XCTUnwrap(mallocLoggerSlot())
        var first: AllocationMeter? = try AllocationMeter()
        first?.remove()
        let second = try AllocationMeter()
        defer { second.remove() }
        first = nil
        XCTAssertNil(first)

        let sink = AllocationSink(capacity: 7)
        sink.makeArrays(7, seed: 3)
        _ = sink.drain()
        let counted = try second.count { sink.makeArrays(7, seed: 5) }

        XCTAssertEqual(sink.drain(), expectedSum(arrays: 7, seed: 5))
        XCTAssertEqual(counted.callingThread, 7)
        XCTAssertFalse(slot.pointee == nil)
        second.remove()
        XCTAssertTrue(slot.pointee == nil)
    }

    func testCountOnRemovedMeterThrows() throws {
        let meter = try AllocationMeter()
        meter.remove()

        XCTAssertThrowsError(try meter.count {}) { error in
            XCTAssertEqual(error as? AllocationMeterError, .meterRemoved)
        }
        XCTAssertThrowsError(try meter.verifyCalibration()) { error in
            XCTAssertEqual(error as? AllocationMeterError, .meterRemoved)
        }
    }

    func testForeignLoggerIsLeftInstalled() throws {
        let slot = try XCTUnwrap(mallocLoggerSlot())
        XCTAssertTrue(slot.pointee == nil)
        let foreignLogger: MallocLogger = { _, _, _, _, _, _ in }
        slot.pointee = foreignLogger
        defer { slot.pointee = nil }
        let installed = unsafeBitCast(slot.pointee, to: UnsafeRawPointer?.self)

        XCTAssertThrowsError(try AllocationMeter()) { error in
            XCTAssertEqual(error as? AllocationMeterError, .loggerAlreadyInstalled)
        }
        XCTAssertEqual(unsafeBitCast(slot.pointee, to: UnsafeRawPointer?.self), installed)

        slot.pointee = nil
        let meter = try AllocationMeter()
        XCTAssertFalse(slot.pointee == nil)
        meter.remove()
        XCTAssertTrue(slot.pointee == nil)
    }
}
