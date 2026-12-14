/// Copy-on-write array wrapper using class-backed buffer and `isKnownUniquelyReferenced`.
/// Provides value semantics with shared storage until mutation is required.
///
/// A value that replaces a shared buffer keeps the last two it replaced as
/// spares and writes into one again once nothing else references it, so a
/// writer whose readers let go a tick or two later stops allocating. A spare is
/// only overwritten while its buffer is unique, and `Array`'s own
/// copy-on-write protects element storage a reader still holds.
///
/// Single-owner invariant: only the simulation owner mutates through `write(_:)`, and
/// concurrent reads of `storage` from other threads are safe because the underlying
/// array's COW semantics protect against data races. The phased material pass is the one
/// exception: the owner takes `uniqueBaseAddress()` / `sharedReadBaseAddress()` serially,
/// and its workers write disjoint elements through those pointers. While such a pointer
/// is live, nothing may call `write(_:)`, `ensureUnique()` or replace the array.
public struct COWArray<Element: Equatable>: Equatable {
    fileprivate final class Buffer: @unchecked Sendable {
        var elements: [Element]
        init(_ elements: [Element]) { self.elements = elements }
    }
    
    private var buffer: Buffer
    /// Replaced buffers that `ensureUnique()` may write into again.
    private var spareNewer: Buffer?
    private var spareOlder: Buffer?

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
            replaceSharedBuffer()
        }
    }

    /// Moves the elements to a buffer nothing else references, a spare if one
    /// is free and else a new one, and keeps the shared buffer as a spare.
    private mutating func replaceSharedBuffer() {
        let shared = buffer
        if let spare = takeFreeSpare() {
            spare.elements.withUnsafeMutableBufferPointer { destination in
                shared.elements.withUnsafeBufferPointer { source in
                    _ = destination.update(fromContentsOf: source)
                }
            }
            buffer = spare
        } else {
            buffer = Buffer(shared.elements)
        }
        spareOlder = spareNewer
        spareNewer = shared
    }

    /// Removes and returns the older spare, else the newer one, that only this
    /// value references and that holds as many elements as the live buffer.
    private mutating func takeFreeSpare() -> Buffer? {
        let count = buffer.elements.count
        if isKnownUniquelyReferenced(&spareOlder), spareOlder?.elements.count == count {
            defer { spareOlder = nil }
            return spareOlder
        }
        if isKnownUniquelyReferenced(&spareNewer), spareNewer?.elements.count == count {
            defer { spareNewer = nil }
            return spareNewer
        }
        return nil
    }

    /// Drops the spare buffers; the next write to a shared buffer allocates.
    mutating func releaseSpares() {
        spareNewer = nil
        spareOlder = nil
    }

    /// The same elements in the same buffer, read-only and without spares.
    var readOnly: ReadOnly {
        ReadOnly(buffer: buffer)
    }

    /// A value sharing the buffer of `readOnly`, without spares.
    init(sharing readOnly: ReadOnly) {
        self.buffer = readOnly.buffer
    }

    /// Test-only: the spare buffers, newer first.
    var spareBuffersForTesting: [AnyObject] {
        [spareNewer, spareOlder].compactMap { $0 }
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

extension COWArray {
    /// A buffer as a snapshot holds it: read-only, without spares, and one
    /// reference wide. A snapshot that kept the spares would stop its source
    /// from ever reusing them, and the full snapshot copies every chunk's
    /// values each tick, so each array costs it one reference, not three.
    struct ReadOnly: Equatable {
        fileprivate let buffer: Buffer

        /// The underlying elements.
        var storage: [Element] {
            buffer.elements
        }

        static func == (lhs: ReadOnly, rhs: ReadOnly) -> Bool {
            lhs.buffer.elements == rhs.buffer.elements
        }
    }
}

// Conditional Sendable conformance: safe when Element is Sendable
// and the single-writer invariant holds.
extension COWArray: Sendable where Element: Sendable {}
extension COWArray.ReadOnly: Sendable where Element: Sendable {}