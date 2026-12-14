import SimulationCore

/// Stub gamepad adapter. The real implementation will use `GCController`
/// on supported platforms.
///
/// This stub exists so the factory compiles on all platforms and the
/// `deadZone` configuration is in place for the future implementation.
///
/// Future mappings:
/// - Left stick X → `horizontal` (−1, 0, 1 after dead zone)
/// - Right stick X/Y → `castAim` (normalized; host converts to `CellPosition`)
/// - Face buttons → jump, paint, cast, **pause**
/// - D-pad / shoulder buttons → material/wand cycling, brush radius
/// - Triggers → fluid actions
@MainActor
public final class GamepadAdapter: InputAdapter {
    public static let adapterID = "gamepad"
    public static let displayName = "Gamepad"

    /// Reserved dead-zone threshold for the future implementation.
    /// The stub does not apply it; values are not clamped here.
    public let deadZone: Float

    public init(bindings: BindingStore) {
        self.deadZone = 0.15
    }

    /// Creates an adapter with a custom dead zone.
    public init(bindings: BindingStore, deadZone: Float) {
        self.deadZone = deadZone
        // Bindings are ignored by the stub; the real implementation will use
        // the `gamepad` section of `BindingStore` to map actions to buttons/axes.
    }

    public func tick(previous: InputSnapshot) -> InputSnapshot {
        // Stub returns an empty snapshot. Real implementation will poll
        // `GCController.current?.extendedGamepad` and translate inputs.
        // The `previous` snapshot is ignored by the stub but must be accepted
        // to satisfy the `InputAdapter` protocol and prove the invariant that
        // `tick` does not depend on prior state.
        return .empty
    }

    public func reset() {
        // No state to clear in the stub.
    }

    public func updateBindings(_ bindings: BindingStore) {
        // No-op for the stub; real implementation will rebind actions.
    }
}
