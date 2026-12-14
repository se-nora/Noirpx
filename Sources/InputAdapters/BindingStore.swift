/// The physical inputs bound to each action. The strings are identifiers that
/// only the adapter reading them interprets.
public struct BindingStore: Sendable, Equatable, Codable {
    public var bindings: [InputAction: [String]]

    public init(bindings: [InputAction: [String]] = [:]) {
        self.bindings = bindings
    }
}
