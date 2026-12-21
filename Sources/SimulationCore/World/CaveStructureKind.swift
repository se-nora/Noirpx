/// The themed structure a biome stamps into its rock, one kind per biome.
/// Raw values name the biome motif.
public enum CaveStructureKind: String, CaseIterable, Equatable, Sendable {
    /// Mossy Surface: a crystal-capped pitch column.
    case mossColumn
    /// Collapsed Mine: timber props under a pitch beam.
    case timberSupport
    /// Coal Works: a lens-shaped pitch seam.
    case coalSeam
    /// Flooded Galleries: crystal pillars under an ice sheet.
    case submergedRuins
    /// Frozen Vault: an ice diamond around a crystal core.
    case frostCrystal
    /// Fungal Hollow: a pitch cap on a crystal stalk.
    case mushroomCap
    /// Ember Shafts: crystal basalt columns.
    case basaltColumn
    /// Crystal Lab: a crystal diamond cluster.
    case crystalCluster

    /// The interior pattern stamped for this kind.
    var template: CaveStructureTemplate {
        let s = Material.solid
        let c = Material.crystal
        let i = Material.ice
        let p = Material.pitch
        switch self {
        case .mossColumn:
            return CaveStructureTemplate(rows: [
                [c, c, c],
                [s, p, s],
                [s, p, s],
                [s, p, s],
                [p, p, p],
            ])
        case .timberSupport:
            return CaveStructureTemplate(rows: [
                [p, p, p, p, p, p, p],
                [s, p, s, s, s, p, s],
                [s, p, s, s, s, p, s],
                [s, p, s, s, s, p, s],
                [s, p, s, s, s, p, s],
            ])
        case .coalSeam:
            return CaveStructureTemplate(rows: [
                [s, p, p, p, p, p, s],
                [p, p, p, p, p, p, p],
                [s, p, p, p, p, p, s],
            ])
        case .submergedRuins:
            return CaveStructureTemplate(rows: [
                [i, i, i, i, i, i, i],
                [c, s, c, s, c, s, c],
                [c, s, c, s, c, s, c],
            ])
        case .frostCrystal:
            return CaveStructureTemplate(rows: [
                [s, s, i, s, s],
                [s, i, i, i, s],
                [i, i, c, i, i],
                [s, i, i, i, s],
                [s, s, i, s, s],
            ])
        case .mushroomCap:
            return CaveStructureTemplate(rows: [
                [s, p, p, p, p, p, s],
                [p, p, p, p, p, p, p],
                [s, s, s, c, s, s, s],
                [s, s, s, c, s, s, s],
                [s, s, c, c, c, s, s],
            ])
        case .basaltColumn:
            return CaveStructureTemplate(rows: [
                [c, s, c, s, c],
                [c, s, c, s, c],
                [c, s, c, s, c],
                [c, s, c, s, c],
                [c, s, c, s, c],
            ])
        case .crystalCluster:
            return CaveStructureTemplate(rows: [
                [s, s, c, s, s],
                [s, c, c, c, s],
                [c, c, c, c, c],
                [s, c, c, c, s],
                [s, s, c, s, s],
            ])
        }
    }
}
