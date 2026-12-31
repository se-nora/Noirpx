/// The catalog's thermal rows, one per raw value, built once. The exchange pass
/// reads this instead of the catalog, whose rows are rebuilt on every read.
enum ThermalPropertyTable {
    /// Indexed by `Material.rawValue`; a raw value without a material reads as
    /// an empty cell. Written once here and never freed.
    nonisolated(unsafe) static let rows: UnsafePointer<ThermalProperties> = {
        let count = Int(UInt8.max) + 1
        let rows = UnsafeMutablePointer<ThermalProperties>.allocate(capacity: count)
        rows.initialize(repeating: .empty, count: count)
        for material in Material.allCases {
            rows[Int(material.rawValue)] = material.properties.thermal
        }
        return UnsafePointer(rows)
    }()
}
