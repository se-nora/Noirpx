/// Type of reward room at the end of a branch.
public enum BranchType: Equatable, Sendable, CaseIterable, Hashable {
    case goldVault      // Dense gold veins
    case spellCache     // Magic liquid pool (placeholder for spell pedestal)
    case flaskStash     // Concentrated magic liquid
    case shortcutUp     // Vertical shaft connecting back toward spawn
}