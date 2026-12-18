/// Turns one source of raw input into an `InputSnapshot` per simulation tick.
///
/// Adapters live on the main actor, where every raw event source delivers;
/// only the `Sendable` snapshot crosses to another thread.
@MainActor public protocol InputAdapter: AnyObject {
    static var adapterID: String { get }
    static var displayName: String { get }
    init(bindings: BindingStore)
    /// The input of the next tick. Call once per simulation tick.
    func tick(previous: InputSnapshot) -> InputSnapshot
    /// Drops all held and pending input.
    func reset()
    func updateBindings(_ bindings: BindingStore)
}

@MainActor extension InputAdapter {
    public func updateBindings(_: BindingStore) {}
}

/// The registry of input adapters.
@MainActor public enum InputAdapterFactory {
    public static var allAdapters: [any InputAdapter.Type] {
        #if os(macOS)
        return [ShimInputAdapter.self, GamepadAdapter.self, TouchAdapter.self, KeyboardMouseAdapter.self]
        #else
        return [ShimInputAdapter.self, GamepadAdapter.self, TouchAdapter.self]
        #endif
    }

    /// The adapter registered as `adapterID`, or nil when there is none.
    public static func make(_ adapterID: String, bindings: BindingStore) -> (any InputAdapter)? {
        allAdapters.first { $0.adapterID == adapterID }?.init(bindings: bindings)
    }
}
