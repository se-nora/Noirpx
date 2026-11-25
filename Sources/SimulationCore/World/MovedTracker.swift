/// Tracks which cells have moved this tick, replacing `Set<CellPosition>`.
///
/// Simulation backs it with per-chunk `UInt64` stamp arrays; ResidentSimulation
/// backs it with a local `Set<CellPosition>`. Both expose the same interface.
public struct MovedTracker {
    public static var empty: MovedTracker {
        MovedTracker(containsCheck: { _ in false }, insertCell: { _ in })
    }

    /// Creates a tracker for testing that records all inserted positions, enabling
    /// `isEmpty` and `first` inspections. Not used in production simulation ticks.
    public init(recordingPositions: Bool = true) {
        let buffer = PositionBuffer()
        self.containsCheck = { buffer.positions.contains($0) }
        self.insertCell = { buffer.positions.append($0) }
        self.buffer = buffer
    }

    private init(
        containsCheck: @escaping (CellPosition) -> Bool,
        insertCell: @escaping (CellPosition) -> Void,
        buffer: PositionBuffer?
    ) {
        self.containsCheck = containsCheck
        self.insertCell = insertCell
        self.buffer = buffer
    }

    /// Creates a tracker backed by custom closures (used by Simulation and
    /// ResidentSimulation). `buffer` is nil — `isEmpty`/`first` are unavailable.
    init(
        containsCheck: @escaping (CellPosition) -> Bool,
        insertCell: @escaping (CellPosition) -> Void
    ) {
        self.containsCheck = containsCheck
        self.insertCell = insertCell
        self.buffer = nil
    }

    private var containsCheck: (CellPosition) -> Bool
    private var insertCell: (CellPosition) -> Void

    /// Optional recording buffer, shared by reference with the closures so
    /// `isEmpty` and `first` reflect insertions made through the tracker.
    private let buffer: PositionBuffer?

    /// Returns true if no positions have been inserted. Only available when the
    /// tracker was created with `init(recordingPositions:)`.
    public var isEmpty: Bool {
        buffer?.positions.isEmpty ?? false
    }

    /// The first inserted position, if any. Only available when the tracker was
    /// created with `init(recordingPositions:)`.
    public var first: CellPosition? {
        buffer?.positions.first
    }

    /// Returns true if the cell was already processed this tick.
    public func contains(_ position: CellPosition) -> Bool {
        containsCheck(position)
    }

    /// Marks the cell as moved this tick.
    public mutating func insert(_ position: CellPosition) {
        insertCell(position)
    }

    /// Unions all positions from `action.moved` (an array) into the tracker.
    /// Does not iterate over existing moved cells — only over the input array.
    public mutating func formUnion(_ positions: [CellPosition]) {
        for pos in positions {
            insert(pos)
        }
    }
}

/// Reference-type buffer shared between MovedTracker closures and computed
/// properties so `isEmpty`/`first` reflect insertions made through the tracker.
private final class PositionBuffer {
    var positions: [CellPosition] = []
}
