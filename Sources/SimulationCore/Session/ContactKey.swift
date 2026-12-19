/// Decides which candidate of a group is kept: the smallest key; equal keys keep
/// the first offer. Offers carry (phase, unit ordinal, index within the unit).
struct ContactKey: Comparable {
    let phase: Int
    let unitOrdinal: Int
    let index: Int

    static func < (lhs: ContactKey, rhs: ContactKey) -> Bool {
        (lhs.phase, lhs.unitOrdinal, lhs.index) < (rhs.phase, rhs.unitOrdinal, rhs.index)
    }
}
