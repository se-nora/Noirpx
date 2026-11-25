/// Fixed-capacity ring buffer.
///
/// Pre-allocates `capacity` elements at construction and overwrites the oldest
/// element once full, so `append` never grows the backing storage. Pure Swift
/// with no platform or clock dependencies; the caller owns all timing and
/// synchronization decisions.
public struct RingBuffer<Element> {
    private var storage: [Element]
    private var head = 0
    private var count = 0
    public let capacity: Int

    public init(capacity: Int, defaultValue: Element) {
        precondition(capacity > 0)
        self.capacity = capacity
        self.storage = Array(repeating: defaultValue, count: capacity)
    }

    /// Overwrites the oldest element once the buffer is full.
    public mutating func append(_ element: Element) {
        storage[head] = element
        head = (head + 1) % capacity
        if count < capacity { count += 1 }
    }

    /// Returns all elements in insertion order (oldest first).
    public var elements: [Element] {
        guard count == capacity else { return Array(storage[0..<count]) }
        return Array(storage[head..<capacity] + storage[0..<head])
    }

    public var isEmpty: Bool { count == 0 }
    public var isFull: Bool { count == capacity }
    public var currentCount: Int { count }
}