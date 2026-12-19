import os

/// Timing samples taken out of a `WorkerTimingLog`, oldest first. Kept by
/// the reader and refilled by every drain, so its arrays keep their storage.
struct WorkerTimingDrain {
    var ticks: [UInt64] = []
    var publishes: [UInt64] = []
}

/// Per-tick worker timing in microseconds: one publish sample per published
/// bundle and one tick sample per advanced tick, recorded on the publishing
/// thread and drained by the main thread each frame. Each kind keeps at most
/// `capacity` samples; a full ring overwrites its oldest. A 0 is a sample.
/// Every method holds the lock only for a bounded copy, so the worker never
/// waits on the main thread's work.
final class WorkerTimingLog: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock()
    private let capacity: Int
    private var ticks: SampleRing
    private var publishes: SampleRing

    init(capacity: Int) {
        self.capacity = capacity
        ticks = SampleRing(capacity: capacity)
        publishes = SampleRing(capacity: capacity)
    }

    /// Records one published bundle's build-and-write time and, when the
    /// bundle came from an advanced tick, that tick's time.
    func record(publishMicroseconds: UInt64, tickMicroseconds: UInt64?) {
        lock.lock()
        publishes.append(publishMicroseconds)
        if let tickMicroseconds {
            ticks.append(tickMicroseconds)
        }
        lock.unlock()
    }

    /// Replaces `drain`'s samples with the log's, oldest first, and empties
    /// the log.
    func drain(into drain: inout WorkerTimingDrain) {
        drain.ticks.removeAll(keepingCapacity: true)
        drain.publishes.removeAll(keepingCapacity: true)
        drain.ticks.reserveCapacity(capacity)
        drain.publishes.reserveCapacity(capacity)
        lock.lock()
        ticks.moveAll(into: &drain.ticks)
        publishes.moveAll(into: &drain.publishes)
        lock.unlock()
    }

    /// Drops every sample not yet drained.
    func discardAll() {
        lock.lock()
        ticks.removeAll()
        publishes.removeAll()
        lock.unlock()
    }
}

/// Fixed ring of samples: preallocated storage, the oldest overwritten once
/// full.
private struct SampleRing {
    private var storage: [UInt64]
    private var head = 0
    private var count = 0
    let capacity: Int

    init(capacity: Int) {
        precondition(capacity > 0)
        self.capacity = capacity
        storage = Array(repeating: 0, count: capacity)
    }

    mutating func append(_ sample: UInt64) {
        storage[(head + count) % capacity] = sample
        if count < capacity {
            count += 1
        } else {
            head = (head + 1) % capacity
        }
    }

    /// Appends the samples to `destination`, oldest first, and empties the ring.
    mutating func moveAll(into destination: inout [UInt64]) {
        for offset in 0..<count {
            destination.append(storage[(head + offset) % capacity])
        }
        removeAll()
    }

    mutating func removeAll() {
        head = 0
        count = 0
    }
}
