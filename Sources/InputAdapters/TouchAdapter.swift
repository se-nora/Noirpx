import Foundation
import SimulationCore

/// Turns touch events into one `InputSnapshot` per tick under fixed control
/// rules; it reads no bindings. The host hit-tests its on-screen controls: a
/// finger that lands on one goes to `press`, a finger that lands in the world
/// goes to `handle`. Both share one id space, and a finger keeps its role until
/// it ends.
///
/// - `jump` and `cast` give their one-shot when the first finger lands and stay
///   held while any finger is down; `moveLeft` and `moveRight` cancel out when
///   both are held. Other actions do nothing.
/// - One world finger counts at a time, further ones are ignored. It never
///   casts.
/// - With paint mode off the world finger sets the aim point, which outlives
///   the finger and is resolved on every tick, so the aim follows the camera.
/// - With paint mode on the world finger paints and leaves the aim alone.
///
/// `paintClicks` and `paintStrokes` stay empty: paint strokes have one path,
/// the host's stroke queue. The adapter reads no clock. The caller is expected
/// to tick every simulation tick, or to call `reset()` / `suspend()` when it
/// stops: records of fingers that never end stay until then.
@MainActor public final class TouchAdapter: InputAdapter {
    public static let adapterID = "touch"
    public static let displayName = "Touch Screen"

    /// Maps an event point to a world cell, or nil when the point hits none.
    /// Without a resolver nothing paints and the aim is the fallback. A host
    /// that stores the closure on itself captures itself weakly.
    public var cellResolver: ((CGPoint) -> CellPosition?)?
    /// Asked on each tick that has no usable aim point. A host that stores the
    /// closure on itself captures itself weakly.
    public var fallbackAim: (() -> CellPosition?)?
    /// A change of value ends the current world touch; pending one-shots stay.
    public var paintMode = false { didSet { if paintMode != oldValue { world = nil } } }
    /// True between `suspend()` and `resume()`; input is dropped meanwhile.
    public private(set) var isSuspended = false

    private enum Control {
        case moveLeft, moveRight, jump, cast

        init?(_ action: InputAction) {
            switch action {
            case .moveLeft: self = .moveLeft
            case .moveRight: self = .moveRight
            case .jump: self = .jump
            case .cast: self = .cast
            case .paint, .collectFluid, .pourFluid, .throwFlask, .wandNext, .wandPrevious, .brushRadiusUp,
                 .brushRadiusDown, .restart, .newRun, .pause, .toggleMap, .toggleInventory, .toggleCrafting,
                 .moveHorizontal, .aimHorizontal, .aimVertical:
                return nil
            }
        }
    }

    private struct WorldTouch {
        let id: Int
        var point: CGPoint
        var hasPressedPaint = false
    }

    /// Fingers on a control. Only which controls are held is asked, so order
    /// never matters.
    private var controls: [Int: Control] = [:]
    private var world: WorldTouch?
    private var aimPoint: CGPoint?

    private var pendingJump = false
    private var pendingCastPress = false
    private var pendingPaintPressCell: CellPosition?
    private var pendingPulseDirection = 0

    /// The control rules are fixed, so the bindings are not read.
    public init(bindings _: BindingStore) {}

    /// World touches, and the end of any finger: `ended` and `cancelled` also
    /// release a control.
    public func handle(_ input: TouchInput) {
        guard !isSuspended else { return }
        switch input {
        case let .began(id, point):
            began(id, at: point)
        case let .moved(id, point):
            follow(id, to: point)
        case let .ended(id, point):
            follow(id, to: point)
            drop(id)
        case let .cancelled(id):
            drop(id)
        }
    }

    /// The finger `id` landed on the control for `action`. A live finger with
    /// the same id is cancelled first.
    public func press(_ action: InputAction, touch id: Int) {
        guard !isSuspended else { return }
        drop(id)
        guard let control = Control(action) else { return }
        if !controls.values.contains(control) {
            switch control {
            case .jump: pendingJump = true
            case .cast: pendingCastPress = true
            case .moveLeft, .moveRight: break
            }
        }
        controls[id] = control
    }

    /// The finger `id` lifted. A one-shot it already gave is kept.
    public func release(touch id: Int) {
        guard !isSuspended else { return }
        drop(id)
    }

    /// `action` for the next tick only, with nothing held, as accessibility
    /// activation needs. A left or right pulse counts only while held movement
    /// gives no direction; the last one wins.
    public func pulse(_ action: InputAction) {
        guard !isSuspended, let control = Control(action) else { return }
        switch control {
        case .jump: pendingJump = true
        case .cast: pendingCastPress = true
        case .moveLeft: pendingPulseDirection = -1
        case .moveRight: pendingPulseDirection = 1
        }
    }

    /// Forgets the aim point, so the aim is the fallback again. A world finger
    /// that is down sets it only when it next moves.
    public func clearAim() {
        aimPoint = nil
    }

    public func tick(previous: InputSnapshot) -> InputSnapshot {
        var paintCell: CellPosition?
        if paintMode, let touch = world {
            paintCell = cellResolver?(touch.point)
            if let paintCell, !touch.hasPressedPaint {
                pressPaint(at: paintCell)
            }
        }
        let held = (controls.values.contains(.moveRight) ? 1 : 0) - (controls.values.contains(.moveLeft) ? 1 : 0)
        let snapshot = InputSnapshot(
            horizontal: Int8(held == 0 ? pendingPulseDirection : held),
            heldJump: controls.values.contains(.jump),
            paintHeld: paintCell != nil,
            paintCell: paintCell,
            castHeld: controls.values.contains(.cast),
            castAim: aimPoint.flatMap { cellResolver?($0) } ?? fallbackAim?(),
            brushRadius: previous.brushRadius,
            selectedMaterial: previous.selectedMaterial,
            explosionBrushSelected: previous.explosionBrushSelected,
            jump: pendingJump,
            paintPressed: pendingPaintPressCell != nil,
            paintPressCell: pendingPaintPressCell,
            castPressed: pendingCastPress
        )
        clearPending()
        return snapshot
    }

    /// Drops every finger and pending one-shot. Keeps the aim, `paintMode`, the
    /// closures and `isSuspended`. Later events for a dropped finger do nothing.
    public func reset() {
        controls.removeAll()
        world = nil
        clearPending()
    }

    /// Resets and drops all input until `resume()`, for example while a menu
    /// covers the view.
    public func suspend() {
        reset()
        isSuspended = true
    }

    public func resume() {
        isSuspended = false
    }

    // MARK: World touch

    private func began(_ id: Int, at point: CGPoint) {
        drop(id)
        guard Self.isFinite(point), world == nil else { return }
        world = WorldTouch(id: id, point: point)
        if paintMode {
            latchPaintPress()
        } else {
            aimPoint = point
        }
    }

    /// Takes the world finger `id` to `point`. An event that does not move it
    /// changes nothing, so lifting a still finger does not bring back an aim
    /// that `clearAim()` dropped.
    private func follow(_ id: Int, to point: CGPoint) {
        guard var touch = world, touch.id == id, Self.isFinite(point), point != touch.point else { return }
        touch.point = point
        world = touch
        if paintMode {
            latchPaintPress()
        } else {
            aimPoint = point
        }
    }

    /// Presses at the cell the point has when its event arrives, so a tap
    /// between two ticks keeps that cell.
    private func latchPaintPress() {
        guard let touch = world, !touch.hasPressedPaint, let cell = cellResolver?(touch.point) else { return }
        pressPaint(at: cell)
    }

    private func pressPaint(at cell: CellPosition) {
        pendingPaintPressCell = cell
        world?.hasPressedPaint = true
    }

    // MARK: State

    /// Forgets the finger `id`; the aim and pending one-shots stay.
    private func drop(_ id: Int) {
        controls[id] = nil
        if world?.id == id {
            world = nil
        }
    }

    private func clearPending() {
        pendingJump = false
        pendingCastPress = false
        pendingPaintPressCell = nil
        pendingPulseDirection = 0
    }

    private static func isFinite(_ point: CGPoint) -> Bool {
        point.x.isFinite && point.y.isFinite
    }
}
