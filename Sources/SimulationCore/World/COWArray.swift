/// Copy-on-write array wrapper using class-backed buffer and `isKnownUniquelyReferenced`.
/// Provides value semantics with shared storage until mutation is required.
///
/// Single-owner invariant: only the simulation owner mutates through `write(_:)`, and
/// concurrent reads of `storage` from other threads are safe because the underlying
/// array's COW semantics protect against data races. The phased material pass is the one
/// exception: the owner takes `uniqueBaseAddress()` / `sharedReadBaseAddress()` serially,
/// and its workers write disjoint elements through those pointers. While such a pointer
/// is live, nothing may call `write(_:)`, `ensureUnique()` or replace the array.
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

    /// Makes the buffer and its element storage unique (copying if either is
    /// shared, including a `storage` copy someone still holds) and returns the
    /// base address of that storage for element writes.
    ///
    /// The address stays valid until the next `write(_:)`, `ensureUnique()`
    /// or array replacement, and while this value keeps its buffer alive.
    mutating func uniqueBaseAddress() -> UnsafeMutablePointer<Element> {
        ensureUnique()
        return buffer.elements.withUnsafeMutableBufferPointer { $0.baseAddress! }
    }

    /// Base address of the current element storage for reads only; never
    /// copies. Valid under the same conditions as `uniqueBaseAddress()`.
    func sharedReadBaseAddress() -> UnsafePointer<Element> {
        buffer.elements.withUnsafeBufferPointer { $0.baseAddress! }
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