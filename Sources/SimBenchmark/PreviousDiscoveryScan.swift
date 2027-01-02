import GamePresentation
import SimulationCore

/// The host's discovery loop before `MaterialDiscoveryScan`, kept as the
/// reference that `--discovery-scan` and the tests compare it with. Nothing
/// that ships calls it.
enum PreviousDiscoveryScan {
    private static let drawableMaterials = Set(MaterialBrush.drawable)

    /// Every material of the counted chunks the loop reaches before it has seen
    /// all that `discovered` lacks, discovered ones included.
    static func found(in snapshot: SimulationSnapshot, streamedFocus: CellPosition?,
                      discovered: Set<Material>) -> Set<Material> {
        guard !discovered.isSuperset(of: drawableMaterials) else { return [] }
        let undiscovered = drawableMaterials.subtracting(discovered)
        let scanRegion = streamedFocus.map { StreamedRunCamera.visibleChunks(focus: $0) }
        var found = Set<Material>()
        for chunk in snapshot.fullChunks where scanRegion?.contains(chunk.position) ?? true {
            for material in chunk.cells where material != .empty {
                found.insert(material)
            }
            if undiscovered.isSubset(of: found) {
                break
            }
        }
        return found
    }
}
