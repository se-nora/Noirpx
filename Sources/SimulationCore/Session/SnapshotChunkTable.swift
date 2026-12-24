/// Chunk entries shared by published snapshots. Written only by the owning
/// simulation's snapshot build, and only while no snapshot references it.
final class SnapshotChunkTable: @unchecked Sendable {
    private(set) var entries: [ChunkPosition: ChunkSnapshot]

    init(entries: [ChunkPosition: ChunkSnapshot] = [:]) {
        self.entries = entries
    }

    /// True when the table holds exactly one entry per position and each
    /// shares its buffers with the live entry there. A position without a
    /// live entry or a stored one makes it false.
    func matches(_ positions: [ChunkPosition], liveEntry: (ChunkPosition) -> ChunkSnapshot?) -> Bool {
        guard entries.count == positions.count else { return false }
        for position in positions {
            guard let live = liveEntry(position), let stored = entries[position],
                  live.sharesStorage(with: stored) else { return false }
        }
        return true
    }

    /// Stores each position's live entry unless the stored one shares its
    /// buffers; positions without a live entry are skipped. When a key that is
    /// not among `positions` survives, the table is emptied (keeping its
    /// capacity) and filled with the live entries again.
    func update(_ positions: [ChunkPosition], liveEntry: (ChunkPosition) -> ChunkSnapshot?) {
        for position in positions {
            guard let live = liveEntry(position) else { continue }
            if let stored = entries[position], live.sharesStorage(with: stored) { continue }
            entries[position] = live
        }
        guard entries.count != positions.count else { return }
        entries.removeAll(keepingCapacity: true)
        for position in positions {
            if let live = liveEntry(position) { entries[position] = live }
        }
    }

    /// Removes the entries at `positions` for which `isStale` returns true.
    func removeEntries(at positions: [ChunkPosition], where isStale: (ChunkPosition) -> Bool) {
        for position in positions where isStale(position) {
            entries.removeValue(forKey: position)
        }
    }

    /// Removes every entry and keeps the storage capacity.
    func clearKeepingCapacity() {
        guard !entries.isEmpty else { return }
        entries.removeAll(keepingCapacity: true)
    }
}
