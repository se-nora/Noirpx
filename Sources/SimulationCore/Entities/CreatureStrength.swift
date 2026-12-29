/// How much force the joints of a kind withstand.
public enum CreatureStrength: CaseIterable, Sendable {
    case frail, ordinary, sturdy, massive

    /// Basic shots that part a joint of this strength.
    func basicShots(isThick: Bool) -> Int {
        switch self {
        case .frail: 1
        case .ordinary: isThick ? 2 : 1
        case .sturdy: isThick ? 3 : 2
        case .massive: isThick ? 10 : 6
        }
    }
}
