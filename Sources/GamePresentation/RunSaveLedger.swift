import Foundation
import GamePersistence

/// The save slots one run is known to occupy, kept by the simulation worker so
/// a death can delete exactly them. Pure value type: no file access.
///
/// Slots enter the ledger only when this run loaded from or saved to them.
/// Closing it at death freezes the set and hands it out once, so a death is
/// handled once however many times it is reported.
public struct RunSaveLedger: Equatable, Sendable {
    /// The run's identity from its slot sidecar; nil for a run without one.
    public private(set) var identity: UUID?
    /// Slots (1...`SaveStore.slotCount`) this run loaded from or saved to.
    public private(set) var knownSlots: Set<Int>
    /// True once `closeForDeath` has run; nothing is recorded afterwards.
    public private(set) var isClosed: Bool

    /// An open ledger that knows no slot.
    public init(identity: UUID?) {
        self.identity = identity
        knownSlots = []
        isClosed = false
    }

    /// Records the slot the run was loaded from. Ignored once closed or for a
    /// slot outside 1...`SaveStore.slotCount`.
    public mutating func recordLoaded(slot: Int) {
        record(slot: slot)
    }

    /// Records a slot the run saved to. Same rules as `recordLoaded`.
    public mutating func recordSaved(slot: Int) {
        record(slot: slot)
    }

    /// Closes the ledger and returns a copy as it stood before closing (still
    /// open, slots intact). Returns nil when it is already closed.
    public mutating func closeForDeath() -> RunSaveLedger? {
        guard !isClosed else { return nil }
        let snapshot = self
        isClosed = true
        return snapshot
    }

    private mutating func record(slot: Int) {
        guard !isClosed, (1...SaveStore.slotCount).contains(slot) else { return }
        knownSlots.insert(slot)
    }
}
