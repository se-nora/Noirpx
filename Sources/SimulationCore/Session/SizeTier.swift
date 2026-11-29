/// Size tier affecting budget cost.
internal enum SizeTier: Int, Equatable, Sendable, CaseIterable {
    case small = 1
    case medium = 2
    case large = 3
    var budgetCost: Int { rawValue }
}