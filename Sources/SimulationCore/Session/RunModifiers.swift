/// Run modifiers that alter gameplay rules for a cave run.
/// Applied deterministically at run creation so the same seed + modifiers
/// always produces the same run.
public struct RunModifiers: OptionSet, Equatable, Sendable, Codable, Hashable {
    public let rawValue: UInt16

    public init(rawValue: UInt16) {
        self.rawValue = rawValue
    }

    /// No modifiers — default behavior.
    public static let none = RunModifiers(rawValue: 0)

    /// Hardcore mode: health starts at 1, sanctuary is skipped,
    /// and the run cannot be saved/resumed.
    public static let hardcore = RunModifiers(rawValue: 1 << 0)

    /// No sanctuary: the safe zone between levels is skipped entirely.
    public static let noSanctuary = RunModifiers(rawValue: 1 << 1)

    /// Pacifist mode: no creatures spawn in the run.
    public static let pacifist = RunModifiers(rawValue: 1 << 2)

    /// Display names for the active modifiers, in declaration order.
    public var modifierNames: [String] {
        var names: [String] = []
        if contains(.hardcore) { names.append("hardcore") }
        if contains(.noSanctuary) { names.append("noSanctuary") }
        if contains(.pacifist) { names.append("pacifist") }
        return names
    }
}