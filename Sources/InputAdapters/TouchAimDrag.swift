import Foundation
import SimulationCore

/// Turns a touch that begins in the right half of the view into a `castAim`
/// cell: the aim follows that finger and stays where it last was after the
/// finger lifts. Platform-free, and it reads no clock.
///
/// This is not an `InputAdapter` and nothing routes it yet. How its `castAim`
/// combines with the long-press `castAim` of `TouchAdapter`, and how the right
/// half overlaps `touch:rightThird` and drag-to-paint, is left to the routing
/// goal and undecided.
///
/// The first touch that begins in the aim zone is the aim touch until it ends
/// or is cancelled; every other touch is ignored for good, because only
/// `began` can claim a touch and a role never changes. A caller that stops
/// feeding events calls `reset()`: an aim touch that never receives `ended` or
/// `cancelled` stays claimed until then.
@MainActor public final class TouchAimDrag {
    /// The view's size in the points of `TouchInput`. The aim zone is the right
    /// half of the view, edges included. Without a positive, finite size no
    /// touch can become the aim touch. It is read when a touch begins only.
    public var viewSize: CGSize = .zero
    /// Maps an event point to a world cell, or nil when the point hits none.
    /// A nil result keeps the last aim, and without a resolver nothing aims.
    /// It is never called with a point that is not finite.
    public var cellResolver: ((CGPoint) -> CellPosition?)?
    /// The cell the aim touch last resolved to; it persists after the touch
    /// ends until `reset()`.
    public private(set) var aim: CellPosition?

    private var aimTouchID: Int?

    public init() {}

    public func handle(_ input: TouchInput) {
        switch input {
        case let .began(id, point):
            began(id, at: point)
        case let .moved(id, point):
            moved(id, to: point)
        case let .ended(id, point):
            ended(id, at: point)
        case let .cancelled(id):
            if id == aimTouchID { aimTouchID = nil }
        }
    }

    /// Returns `previous` with only `castAim` replaced, and only while an aim
    /// exists. It changes no state.
    public func tick(previous: InputSnapshot) -> InputSnapshot {
        var snapshot = previous
        if let aim { snapshot.castAim = aim }
        return snapshot
    }

    /// Drops the aim touch and the aim. `viewSize` and `cellResolver` stay.
    public func reset() {
        aimTouchID = nil
        aim = nil
    }

    private func began(_ id: Int, at point: CGPoint) {
        guard Self.isFinite(point) else { return }
        if id == aimTouchID { aimTouchID = nil }
        guard aimTouchID == nil, isInAimZone(point) else { return }
        aimTouchID = id
        resolveAim(at: point)
    }

    private func moved(_ id: Int, to point: CGPoint) {
        guard id == aimTouchID, Self.isFinite(point) else { return }
        resolveAim(at: point)
    }

    private func ended(_ id: Int, at point: CGPoint) {
        guard id == aimTouchID else { return }
        if Self.isFinite(point) { resolveAim(at: point) }
        aimTouchID = nil
    }

    private func resolveAim(at point: CGPoint) {
        if let cell = cellResolver?(point) { aim = cell }
    }

    private func isInAimZone(_ point: CGPoint) -> Bool {
        let width = viewSize.width
        let height = viewSize.height
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return false }
        return point.x * 2 >= width && point.x <= width && point.y >= 0 && point.y <= height
    }

    private static func isFinite(_ point: CGPoint) -> Bool {
        point.x.isFinite && point.y.isFinite
    }
}
