/// Save codes of the player's outcome and damage causes, one table for every
/// format that persists them: the canonical run format (`SaveCodec`) and the
/// streamed run format (`StreamedRunCodec`). A cause is written as its code
/// or 0 for none, so an appended cause changes both formats.
extension PlayerVitals.Outcome {
    /// 0 playing, 1 died.
    var saveCode: UInt8 {
        switch self {
        case .playing: return 0
        case .died: return 1
        }
    }

    /// The outcome `saveCode` names; nil for an unknown code.
    init?(saveCode: UInt8) {
        guard let outcome = Self.allCases.first(where: { $0.saveCode == saveCode }) else { return nil }
        self = outcome
    }
}

extension PlayerVitals.DamageCause {
    /// 1...10; 0 is reserved for no cause.
    var saveCode: UInt8 {
        switch self {
        case .contact: return 1
        case .explosion: return 2
        case .fire: return 3
        case .lava: return 4
        case .acid: return 5
        case .fallDamage: return 6
        case .fellBelowLimit: return 7
        case .fallingIce: return 8
        case .creatureProjectile: return 9
        case .poison: return 10
        }
    }

    /// The cause `saveCode` names; nil for 0 (no cause) and for an unknown
    /// code, which callers tell apart.
    init?(saveCode: UInt8) {
        guard let cause = Self.allCases.first(where: { $0.saveCode == saveCode }) else { return nil }
        self = cause
    }
}
