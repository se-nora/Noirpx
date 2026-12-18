/// Incremental-consumer reconstruction, digest invariance and dirty-tracking
/// precision for the incremental snapshot harness.
///
/// `SimBenchmark --incremental` and `IncrementalSnapshotTests` share these
/// definitions, so the JSON metrics and the test gates measure the same thing.
/// Everything here is pure: no clock, no randomness.

import SimulationCore

/// Rebuilds a tick's chunk state the way an incremental consumer would:
/// previous tick's published chunks, minus `removed`, overwritten by `dirty`.
/// No filtering by `allKeys`: a chunk that disappears without being reported
/// in `removed` must surface as a mismatch, not be masked.
enum IncrementalReconstruction {
    static func chunksByPosition(_ snapshot: SimulationSnapshot) -> [ChunkPosition: ChunkSnapshot] {
        var chunks: [ChunkPosition: ChunkSnapshot] = [:]
        chunks.reserveCapacity(snapshot.chunks.allCount)
        for chunk in snapshot.fullChunks {
            chunks[chunk.position] = chunk
        }
        return chunks
    }

    static func apply(previous: [ChunkPosition: ChunkSnapshot],
                      dirty: [ChunkSnapshot],
                      removed: Set<ChunkPosition>) -> [ChunkPosition: ChunkSnapshot] {
        var chunks = previous
        for position in removed {
            chunks.removeValue(forKey: position)
        }
        for chunk in dirty {
            chunks[chunk.position] = chunk
        }
        return chunks
    }

    /// Chunk payload from `chunks`; tick, seed, randomState, blastFlash, projectiles,
    /// debris, rigidBodies and chunkFlows copied from `live`. Only the chunk payload is under test.
    static func snapshot(chunks: [ChunkPosition: ChunkSnapshot],
                         copyingNonChunkFieldsFrom live: SimulationSnapshot) -> SimulationSnapshot {
        SimulationSnapshot(
            tick: live.tick,
            seed: live.seed,
            randomState: live.randomState,
            chunks: SimulationSnapshot.IncrementalChunks(
                dirty: [],
                fullKeys: Set(chunks.keys),
                allCount: chunks.count,
                all: chunks
            ),
            blastFlash: live.blastFlash,
            projectiles: live.projectiles,
            debris: live.debris,
            rigidBodies: live.rigidBodies,
            chunkFlows: live.chunkFlows
        )
    }

    /// Sorted (y, x) positions whose chunk differs or exists on one side only. Diagnostics only.
    static func differingPositions(_ lhs: [ChunkPosition: ChunkSnapshot],
                                   _ rhs: [ChunkPosition: ChunkSnapshot]) -> [ChunkPosition] {
        Set(lhs.keys).union(rhs.keys)
            .filter { lhs[$0] != rhs[$0] }
            .sorted { $0.y < $1.y || ($0.y == $1.y && $0.x < $1.x) }
    }
}

/// One tick's digest comparison between the full-copy snapshot, the cache-path
/// snapshot and the incremental consumer's reconstruction.
struct DigestInvarianceSample {
    let tick: UInt64
    /// (a) First `snapshot` call of the tick.
    let fullCopyDigest: UInt64
    /// (b) Second same-tick `snapshot` call. (b) == (a) holds by construction:
    /// nothing mutates the world between the two same-tick calls, so the second
    /// call rebuilds dirty positions from the same live chunks and reuses the
    /// first call's cache for the rest (`Simulation.swift:318-358`). (b) is a
    /// sanity check only; dirty-set completeness across ticks is covered by (c).
    let cachePathDigest: UInt64
    /// (c) Previous tick's (a) chunks with this tick's incremental payload applied.
    let reconstructedDigest: UInt64
    let reconstructedKeysMatchAllKeys: Bool
    /// Empty unless (c) != (a).
    let differingPositions: [ChunkPosition]

    var matches: Bool {
        fullCopyDigest == cachePathDigest
            && cachePathDigest == reconstructedDigest
            && reconstructedKeysMatchAllKeys
    }

    /// One-line diagnostic for failure messages and the CLI's stderr report.
    var diagnostic: String {
        let positions = differingPositions.map { "(\($0.x),\($0.y))" }.joined(separator: ",")
        return "tick=\(tick) fullCopy=\(hex(fullCopyDigest)) cachePath=\(hex(cachePathDigest)) "
            + "reconstructed=\(hex(reconstructedDigest)) "
            + "reconstructedKeysMatchAllKeys=\(reconstructedKeysMatchAllKeys) "
            + "differingPositions=[\(positions)]"
    }

    private func hex(_ digest: UInt64) -> String {
        let digits = String(digest, radix: 16)
        return String(repeating: "0", count: 16 - digits.count) + digits
    }
}

/// Tracks the incremental consumer's chunk state across ticks and compares
/// its reconstruction against the published full snapshot every tick.
struct DigestInvarianceChecker {
    private var previousChunks: [ChunkPosition: ChunkSnapshot]

    init(primedWith baseline: SimulationSnapshot) {
        previousChunks = IncrementalReconstruction.chunksByPosition(baseline)
    }

    /// Computes (a), (b), (c), then stores `first`'s chunks as the next tick's baseline.
    mutating func check(first: SimulationSnapshot,
                        second: SimulationSnapshot,
                        incremental: IncrementalSnapshot) -> DigestInvarianceSample {
        let firstChunks = IncrementalReconstruction.chunksByPosition(first)
        let reconstructedChunks = IncrementalReconstruction.apply(
            previous: previousChunks, dirty: incremental.dirty, removed: incremental.removed)
        let fullCopyDigest = first.digest
        let reconstructedDigest = IncrementalReconstruction.snapshot(
            chunks: reconstructedChunks, copyingNonChunkFieldsFrom: first).digest
        let differing = reconstructedDigest == fullCopyDigest
            ? []
            : IncrementalReconstruction.differingPositions(reconstructedChunks, firstChunks)
        previousChunks = firstChunks
        return DigestInvarianceSample(
            tick: first.tick,
            fullCopyDigest: fullCopyDigest,
            cachePathDigest: second.digest,
            reconstructedDigest: reconstructedDigest,
            reconstructedKeysMatchAllKeys: Set(reconstructedChunks.keys) == incremental.allKeys,
            differingPositions: differing
        )
    }
}

enum DirtyChunkClassification: Equatable {
    case spurious
    case changed
    case nonComparable
}

/// Dirty-tracking precision (PO ruling 2026-12-05). A published dirty chunk is
/// spurious when the previous tick's published chunk at the same position exists
/// and is equal (ChunkSnapshot ==: cells, thermal, velocityY, travelRemainder).
/// No previous entry → non-comparable, excluded from numerator and denominator.
enum DirtyChunkPrecision {
    static func classify(_ dirty: ChunkSnapshot, previous: ChunkSnapshot?) -> DirtyChunkClassification {
        guard let previous else { return .nonComparable }
        return previous == dirty ? .spurious : .changed
    }

    /// `previous` is the prior tick's `first` snapshot (before drain); lookup by
    /// position via `previous.chunk(at:)`. Implemented with `classify` only.
    static func tally(dirty: [ChunkSnapshot], previous: SimulationSnapshot) -> (spurious: Int, comparable: Int) {
        var spurious = 0
        var comparable = 0
        for chunk in dirty {
            switch classify(chunk, previous: previous.chunk(at: chunk.position)) {
            case .spurious:
                spurious += 1
                comparable += 1
            case .changed:
                comparable += 1
            case .nonComparable:
                break
            }
        }
        return (spurious, comparable)
    }
}
