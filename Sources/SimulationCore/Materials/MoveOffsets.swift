/// The (dx, dy) steps a moving material may take, in the order it tries them.
/// Holds up to five, stored inline: every acting cell builds one each turn, so
/// it must not allocate.
struct MoveOffsets {
    let count: Int
    private let first: (Int, Int)
    private let second: (Int, Int)
    private let third: (Int, Int)
    private let fourth: (Int, Int)
    private let fifth: (Int, Int)

    init() {
        self.init(count: 0)
    }

    init(_ first: (Int, Int), _ second: (Int, Int), _ third: (Int, Int)) {
        self.init(count: 3, first, second, third)
    }

    init(_ first: (Int, Int), _ second: (Int, Int), _ third: (Int, Int), _ fourth: (Int, Int)) {
        self.init(count: 4, first, second, third, fourth)
    }

    init(_ first: (Int, Int), _ second: (Int, Int), _ third: (Int, Int), _ fourth: (Int, Int),
         _ fifth: (Int, Int)) {
        self.init(count: 5, first, second, third, fourth, fifth)
    }

    private init(count: Int, _ first: (Int, Int) = (0, 0), _ second: (Int, Int) = (0, 0),
                 _ third: (Int, Int) = (0, 0), _ fourth: (Int, Int) = (0, 0), _ fifth: (Int, Int) = (0, 0)) {
        self.count = count
        self.first = first
        self.second = second
        self.third = third
        self.fourth = fourth
        self.fifth = fifth
    }

    subscript(index: Int) -> (Int, Int) {
        precondition(index >= 0 && index < count, "Move offset index out of range")
        switch index {
        case 0: return first
        case 1: return second
        case 2: return third
        case 3: return fourth
        default: return fifth
        }
    }
}
