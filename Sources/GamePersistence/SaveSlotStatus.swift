import Foundation

/// Header-level state of one save slot, as reported by `SaveStore.slotStatuses()`.
///
/// `.occupied` means the slot passed the same header and sidecar checks that
/// `SaveStore.load(slot:)` applies; the payload itself is not decoded.
public enum SaveSlotStatus: Equatable, Sendable {
    case empty
    case occupied(SaveSlotMetadata)
    case corrupted

    /// Sidecar metadata when the slot is occupied, otherwise nil.
    public var metadata: SaveSlotMetadata? {
        if case .occupied(let metadata) = self {
            return metadata
        }
        return nil
    }

    /// One `.empty` entry per save slot.
    public static let allEmpty: [SaveSlotStatus] = Array(repeating: .empty, count: SaveStore.slotCount)
}
