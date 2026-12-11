/// Decides which candidate of a group is kept: the smallest key. Scan offers all
/// carry `.scan`, so equal keys keep the first offer (scan order). Phased offers
/// carry (phase, unit ordinal, index within the unit).
struct ContactKey: Comparable {
    let phase: Int
    let unitOrdinal: Int
    let index: Int

    static let scan = ContactKey(phase: 0, unitOrdinal: 0, index: 0)

    static func < (lhs: ContactKey, rhs: ContactKey) -> Bool {
        (lhs.phase, lhs.unitOrdinal, lhs.index) < (rhs.phase, rhs.unitOrdinal, rhs.index)
    }
}
