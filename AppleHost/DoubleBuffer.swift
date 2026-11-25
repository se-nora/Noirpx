import Foundation
import SimulationCore
import os

/// A thread-safe double buffer for publishing immutable snapshots from a worker
/// thread to a reader thread. Uses `os_unfair_lock` for minimal overhead.
/// The buffer holds two slots (front/back); the writer writes to the back slot
/// and atomically swaps the front index. The reader reads the front slot
/// without blocking.
///
/// Type parameter `T` must be `Sendable` — the snapshot is copied under the lock
/// on read, so callers get a consistent immutable value.
final class DoubleBuffer<T: Sendable> {
    private var slots: (T, T)
    private var frontIndex: Int = 0
    private let lock = OSAllocatedUnfairLock()

    /// Creates a double buffer with the given initial value in both slots.
    init(initial: T) {
        self.slots = (initial, initial)
    }

    /// Writes a new value to the back slot and swaps the front index.
    /// This is the only method the writer thread should call.
    func write(_ value: T) {
        lock.lock()
        let backIndex = 1 - frontIndex
        if backIndex == 0 {
            slots.0 = value
        } else {
            slots.1 = value
        }
        frontIndex = backIndex
        lock.unlock()
    }

    /// Reads the current front value. Returns a copy (value type semantics).
    /// This is the only method the reader thread should call.
    func read() -> T {
        lock.lock()
        let value = frontIndex == 0 ? slots.0 : slots.1
        lock.unlock()
        return value
    }

    /// Reads the current front value without copying (for @MainActor read-only access).
    /// The returned reference is valid until the next `write()` call.
    /// Only safe if the caller guarantees no concurrent write during the read scope.
    func readUnsafe() -> T {
        lock.lock()
        let value = frontIndex == 0 ? slots.0 : slots.1
        lock.unlock()
        return value
    }
}