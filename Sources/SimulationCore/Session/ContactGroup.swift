/// The deduplication key of a contact event: one reaction group per
/// (actor, other, bucket) and one burning group per bucket.
enum ContactGroup: Hashable {
    case reaction(actor: Material, other: Material, bucket: ContactBucket)
    case burning(bucket: ContactBucket)

    var bucket: ContactBucket {
        switch self {
        case .reaction(_, _, let bucket), .burning(let bucket):
            return bucket
        }
    }

    var isReaction: Bool {
        switch self {
        case .reaction: return true
        case .burning: return false
        }
    }
}
