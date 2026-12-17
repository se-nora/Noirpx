import Foundation
import GamePersistence

/// One slot a death could not delete, with the line the status bar shows.
public struct RunSaveDeletionFailure: Equatable, Sendable {
    public let slot: Int
    public let message: String

    public init(slot: Int, message: String) {
        self.slot = slot
        self.message = message
    }
}

/// Which slots a dead run's saves occupy, and their deletion. Selection is pure
/// and `deleteSlots` is the only code here that touches files.
public enum RunSaveDeletion {
    /// The slots to delete at death, ascending. `statuses[i]` is slot `i + 1`.
    ///
    /// With an identity: occupied slots whose sidecar carries it, and known
    /// corrupted slots (a garbled identity reads as corrupted). A known slot
    /// now holding another identity is kept.
    /// Without one: known slots occupied with no identity, and known corrupted
    /// slots. A nil identity never matches another nil one, so an unknown slot
    /// without an identity is never deleted. An unknown corrupted slot is never
    /// deleted either.
    public static func slotsToDelete(
        identity: UUID?, knownSlots: Set<Int>, statuses: [SaveSlotStatus]
    ) -> [Int] {
        var slots: [Int] = []
        for (index, status) in statuses.enumerated() {
            let slot = index + 1
            guard (1...SaveStore.slotCount).contains(slot) else { break }
            let isKnown = knownSlots.contains(slot)
            switch status {
            case .empty:
                continue
            case .corrupted:
                if isKnown { slots.append(slot) }
            case .occupied(let metadata):
                if let identity {
                    if metadata.runIdentity == identity { slots.append(slot) }
                } else if isKnown, metadata.runIdentity == nil {
                    slots.append(slot)
                }
            }
        }
        return slots
    }

    /// Deletes each of `slots` from `store`, continuing past a failure. Returns
    /// one failure per slot that could not be deleted, in the order given.
    public static func deleteSlots(_ slots: [Int], in store: SaveStore) -> [RunSaveDeletionFailure] {
        var failures: [RunSaveDeletionFailure] = []
        for slot in slots {
            do {
                try store.delete(slot: slot)
            } catch {
                failures.append(RunSaveDeletionFailure(
                    slot: slot,
                    message: RunPersistenceMessages.message(operation: .delete, slot: slot, error: error)
                ))
            }
        }
        return failures
    }
}
