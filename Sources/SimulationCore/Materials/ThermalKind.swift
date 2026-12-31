/// Which thermal row a material has. Catalog rows are rebuilt on every read,
/// several times per cell and tick, so they carry this byte instead of the
/// whole `ThermalProperties` row.
enum ThermalKind: UInt8, CaseIterable, Sendable {
    /// Rock, soil, metal and glass.
    case ground
    case empty
    case fuel
    case fire
    case ice
    case water
    case steam
    case lava
    case permafrost

    var properties: ThermalProperties {
        switch self {
        case .ground: ThermalProperties()
        case .empty: .empty
        case .fuel: .fuel
        case .fire: .fire
        case .ice: .ice
        case .water: .water
        case .steam: .steam
        case .lava: .lava
        case .permafrost: .permafrost
        }
    }
}
