import Foundation
import SimulationCore
import os

/// A thread-safe double buffer for publishing immutable snapshots from a worker
/// thread to a reader thread. Uses `os_unfair_lock` for minimal overhead.
/// The buffer holds two slots (front/back); the writer writes to the back slot
/// and atomically swaps the front index. The reader reads the front slot
/// without blocking.
///
/// Each slot also holds the value's publication time (`ProcessInfo.systemUptime`
/// seconds by default), so a reader can tell when the front value was published.
///
/// Type parameter `T` must be `Sendable` — the snapshot is copied under the lock
/// on read, so callers get a consistent immutable value.
final class DoubleBuffer<T: Sendable> {
    private var slots: ((T, Double), (T, Double))
    private var frontIndex: Int = 0
    private let lock = OSAllocatedUnfairLock()

    /// Creates a double buffer with the given initial value in both slots,
    /// stamped as published at time 0.
    init(initial: T) {
        self.slots = ((initial, 0), (initial, 0))
    }

    /// Writes a new value with its publication time to the back slot and swaps
    /// the front index. This is the only method the writer thread should call.
    func write(_ value: T, publishedAt: Double = ProcessInfo.processInfo.systemUptime) {
        lock.lock()
        let backIndex = 1 - frontIndex
        if backIndex == 0 {
            slots.0 = (value, publishedAt)
        } else {
            slots.1 = (value, publishedAt)
        }
        frontIndex = backIndex
        lock.unlock()
    }

    /// Reads the current front value. Returns a copy (value type semantics).
    /// This is the only method the reader thread should call.
    func read() -> T {
        lock.lock()
        let value = frontIndex == 0 ? slots.0.0 : slots.1.0
        lock.unlock()
        return value
    }

    /// Reads the current front value and its publication time under one lock,
    /// so the time always belongs to the returned value.
    func readPublished() -> (value: T, publishedAt: Double) {
        lock.lock()
        let slot = frontIndex == 0 ? slots.0 : slots.1
        lock.unlock()
        return (value: slot.0, publishedAt: slot.1)
    }

    /// Reads the current front value without copying (for @MainActor read-only access).
    /// The returned reference is valid until the next `write()` call.
    /// Only safe if the caller guarantees no concurrent write during the read scope.
    func readUnsafe() -> T {
        lock.lock()
        let value = frontIndex == 0 ? slots.0.0 : slots.1.0
        lock.unlock()
        return value
    }
}
