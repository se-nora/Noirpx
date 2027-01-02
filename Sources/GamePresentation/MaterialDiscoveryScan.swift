import SimulationCore

/// The host's material discovery scan: the drawable materials in a snapshot
/// that are not discovered yet.
///
/// It keeps no state between calls, so a skipped snapshot or a new run cannot
/// make it miss a material.
public enum MaterialDiscoveryScan {
    /// Every drawable material, one bit per raw value.
    private static let drawableMask: UInt32 = MaterialBrush.drawable.reduce(0) { $0 | bit($1) }

    /// The drawable materials of the counted chunks of `snapshot` that
    /// `discovered` does not hold, in raw-value order. A call that finds
    /// nothing new returns an empty array and allocates nothing.
    ///
    /// - Parameter streamedFocus: the camera focus of a streamed run, whose
    ///   counted chunks are those of the view around it
    ///   (`StreamedRunCamera.visibleChunks`); nil for a cave run, where every
    ///   live chunk counts, on screen or not.
    public static func newMaterials(in snapshot: SimulationSnapshot, streamedFocus: CellPosition?,
                                    discovered: Set<Material>) -> [Material] {
        var undiscovered = drawableMask
        for material in discovered {
            undiscovered &= ~bit(material)
        }
        guard undiscovered != 0 else { return [] }

        // The scan stops at the first chunk that leaves nothing to look for.
        var missing = undiscovered
        if let streamedFocus {
            let region = StreamedRunCamera.visibleChunks(focus: streamedFocus)
            rows: for y in region.y {
                for x in region.x {
                    missing &= ~materialBits(at: ChunkPosition(x: x, y: y), in: snapshot)
                    if missing == 0 { break rows }
                }
            }
        } else {
            for position in snapshot.chunks.fullKeys {
                missing &= ~materialBits(at: position, in: snapshot)
                if missing == 0 { break }
            }
        }

        let found = undiscovered & ~missing
        guard found != 0 else { return [] }
        return MaterialBrush.drawable.filter { found & bit($0) != 0 }
    }

    private static func bit(_ material: Material) -> UInt32 {
        1 << UInt32(material.rawValue)
    }

    /// The materials of the chunk at `position`, one bit per raw value; none
    /// without a live chunk there.
    private static func materialBits(at position: ChunkPosition, in snapshot: SimulationSnapshot) -> UInt32 {
        guard let cells = snapshot.chunk(at: position)?.cells else { return 0 }
        // A cell is one byte, and neighbouring cells mostly hold one material,
        // so the cells are read eight at a time and a word equal to the one
        // before it adds nothing.
        return cells.withUnsafeBytes { bytes in
            precondition(bytes.count.isMultiple(of: 8))
            var bits: UInt32 = 0
            // No material has the raw value 255, so no word of cells is this.
            var previous = UInt64.max
            for offset in stride(from: 0, to: bytes.count, by: 8) {
                let word = bytes.loadUnaligned(fromByteOffset: offset, as: UInt64.self)
                guard word != previous else { continue }
                previous = word
                for shift in stride(from: 0, to: 64, by: 8) {
                    bits |= 1 &<< UInt32(truncatingIfNeeded: (word >> shift) & 0xFF)
                }
            }
            return bits
        }
    }
}
