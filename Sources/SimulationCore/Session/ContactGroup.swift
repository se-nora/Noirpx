/// The deduplication key of a contact event: one reaction group per
/// (actor, other, bucket), one splash group per (faller, liquid, bucket) and one
/// burning group per bucket.
enum ContactGroup: Hashable {
    case reaction(actor: Material, other: Material, bucket: ContactBucket)
    case splash(faller: Material, liquid: Material, bucket: ContactBucket)
    case burning(bucket: ContactBucket)

    var bucket: ContactBucket {
        switch self {
        case .reaction(_, _, let bucket), .splash(_, _, let bucket), .burning(let bucket):
            return bucket
        }
    }

    /// Order between kinds of event: the lower rank is kept and played first.
    var rank: Int {
        switch self {
        case .reaction: return 0
        case .splash: return 1
        case .burning: return 2
        }
    }
}
