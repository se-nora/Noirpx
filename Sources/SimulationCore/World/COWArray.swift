/// Copy-on-write array wrapper using class-backed buffer and `isKnownUniquelyReferenced`.
/// Provides value semantics with shared storage until mutation is required.
/// 
/// Single-writer invariant: mutation (via `ensureUnique()` + `mutableStorage`) only occurs
/// on the simulation thread. Concurrent reads of `storage` from other threads are safe
/// because the underlying array's COW semantics protect against data races.
public struct COWArray<Element: Equatable>: Equatable {
    private final class Buffer: @unchecked Sendable {
        var elements: [Element]
        init(_ elements: [Element]) { self.elements = elements }
    }
    
    private var buffer: Buffer
    
    /// Creates a COWArray wrapping the given array.
    public init(_ elements: [Element]) {
        self.buffer = Buffer(elements)
    }
    
    /// The underlying elements (read-only access).
    public var storage: [Element] {
        buffer.elements
    }
    
    /// Returns a new COWArray with a unique copy of the buffer.
    public func copy() -> COWArray<Element> {
        COWArray(buffer.elements)
    }
    
    /// Ensures the buffer is uniquely referenced, copying if shared.
    /// Call before any mutation to maintain value semantics.
    public mutating func ensureUnique() {
        if !isKnownUniquelyReferenced(&buffer) {
            buffer = Buffer(buffer.elements)
        }
    }
    
    /// Mutable access to the underlying elements (read-only; use `write(_:)` for safe mutation).
    public var mutableStorage: [Element] {
        buffer.elements
    }
    
    /// Safe mutating write: ensures unique buffer then applies the modification.
    /// Use this instead of direct `mutableStorage` assignment when possible.
    public mutating func write(_ modify: (inout [Element]) -> Void) {
        ensureUnique()
        modify(&buffer.elements)
    }
    
    /// Internal: buffer identity for testing COW sharing (===).
    internal var bufferIdentity: ObjectIdentifier {
        ObjectIdentifier(buffer)
    }
    
    // MARK: - Equatable
    
    public static func == (lhs: COWArray<Element>, rhs: COWArray<Element>) -> Bool {
        lhs.buffer.elements == rhs.buffer.elements
    }
}

// Conditional Sendable conformance: safe when Element is Sendable
// and the single-writer invariant holds.
extension COWArray: Sendable where Element: Sendable {}