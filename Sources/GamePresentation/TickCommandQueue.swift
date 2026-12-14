import Foundation

/// A generic FIFO queue that stores commands with a target tick index.
/// Commands are drained in FIFO order up to and including a given tick.
/// Stable ordering within the same tick is preserved.
/// Thread-unsafe: callers must provide their own synchronization.
public struct TickCommandQueue<Command> {
    private var storage: [(command: Command, targetTick: UInt64)] = []
    
    public init() {}
    
    /// Enqueues a command to be processed at or before `targetTick`.
    /// Commands are appended to the end, preserving FIFO order within the same tick.
    public mutating func enqueue(_ command: Command, targetTick: UInt64) {
        storage.append((command, targetTick))
    }
    
    /// Drains and returns all commands whose `targetTick <= upToTick`, in FIFO order.
    /// Removes the drained commands from the queue.
    public mutating func drain(upToTick: UInt64) -> [Command] {
        guard hasCommand(dueBy: upToTick) else { return [] }
        var drained: [Command] = []
        var remaining: [(command: Command, targetTick: UInt64)] = []
        remaining.reserveCapacity(storage.count)
        
        for entry in storage {
            if entry.targetTick <= upToTick {
                drained.append(entry.command)
            } else {
                remaining.append(entry)
            }
        }
        
        storage = remaining
        return drained
    }
    
    /// `drain` runs every tick and must not allocate when nothing is due. A
    /// plain loop: `contains(where:)` allocates in this unspecialized generic code.
    private func hasCommand(dueBy tick: UInt64) -> Bool {
        for entry in storage where entry.targetTick <= tick {
            return true
        }
        return false
    }
    
    /// Returns `true` if the queue is empty.
    public var isEmpty: Bool {
        storage.isEmpty
    }
    
    /// Returns the number of pending commands.
    public var count: Int {
        storage.count
    }
}

extension TickCommandQueue: Sendable where Command: Sendable {}