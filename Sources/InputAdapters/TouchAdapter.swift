import Foundation
import SimulationCore

/// Turns touch events into one `InputSnapshot` per tick, using the `touch`
/// section of `BindingStore`: `touch:leftThird`, `touch:centerBottom` and
/// `touch:rightThird` for the movement and jump zones, `touch:drag` for paint
/// and `touch:longPress` for cast. An action with no valid binding is unbound,
/// and a zone no action is bound to does not exist.
///
/// A touch that begins in a zone (the bottom 30 % of the view, split in
/// thirds) holds that zone's actions until it ends. The first other touch is
/// the world touch: a tap paints one click, a drag past `dragSlop` paints
/// while it moves, and a touch held for `longPressTicks` ticks without
/// leaving the slop casts while it stays down. Further touches are ignored
/// until the world touch ends.
///
/// Time is counted in ticks, so the adapter reads no clock. One-shots are
/// resolved when their event arrives and held until the next `tick`. The
/// caller is expected to tick every simulation tick, or to call `reset()` /
/// `suspend()` when it stops: records of touches that never receive `ended` or
/// `cancelled` stay until then.
@MainActor public final class TouchAdapter: InputAdapter {
    public static let adapterID = "touch"
    public static let displayName = "Touch Screen"
    /// Ticks a world touch stays within the slop before it becomes a long
    /// press: 0.35 s at 60 Hz. The first tick after the touch begins counts as 1.
    public static let longPressTicks = 21

    /// The view's size in the points of `TouchInput`. Without a positive,
    /// finite size no zone exists and every touch is a world touch.
    public var viewSize: CGSize = .zero
    /// Maps an event point to a world cell, or nil when the point hits none.
    /// Without a resolver a touch never has a cell: nothing is painted or
    /// aimed, and a long press still casts.
    public var cellResolver: ((CGPoint) -> CellPosition?)?
    /// How far a world touch may move before it is a drag. A value that is not
    /// finite or not positive counts as 0.
    public var dragSlop: CGFloat = 10
    /// True between `suspend()` and `resume()`; events are dropped meanwhile.
    public private(set) var isSuspended = false

    private enum Zone: String, Hashable {
        case leftThird = "touch:leftThird"
        case centerBottom = "touch:centerBottom"
        case rightThird = "touch:rightThird"
    }

    private enum Role {
        case zone(Zone)
        case world
        case ignored
    }

    private enum Gesture {
        case pending
        case drag
        case longPress
    }

    private struct TouchRecord {
        let id: Int
        let role: Role
    }

    private struct WorldTouch {
        let id: Int
        let start: CGPoint
        var cell: CellPosition?
        var ticks: Int
        var gesture: Gesture
    }

    private var zoneActions: [Zone: Set<InputAction>] = [:]
    private var paintEnabled = false
    private var castEnabled = false

    /// Live touches in begin order.
    private var touches: [TouchRecord] = []
    private var world: WorldTouch?

    private var pendingJump = false
    private var pendingPaintPressCell: CellPosition?
    private var pendingCastPress = false
    private var pendingClickCells: [CellPosition] = []

    public init(bindings: BindingStore) {
        applyBindings(bindings)
    }

    /// Replaces the lookup tables. Held touches stay held: a touch keeps the
    /// zone it began in, and its actions are looked up under the new bindings
    /// at the next tick, without a press edge. Pending one-shots are kept.
    public func updateBindings(_ bindings: BindingStore) {
        applyBindings(bindings)
    }

    public func handle(_ input: TouchInput) {
        guard !isSuspended else { return }
        switch input {
        case let .began(id, point):
            began(id, at: point)
        case let .moved(id, point):
            moved(id, to: point)
        case let .ended(id, point):
            ended(id, at: point)
        case let .cancelled(id):
            remove(id)
        }
    }

    public func tick(previous: InputSnapshot) -> InputSnapshot {
        if var touch = world {
            if touch.ticks < Self.longPressTicks {
                touch.ticks += 1
            }
            if touch.ticks >= Self.longPressTicks, touch.gesture == .pending {
                touch.gesture = .longPress
                if castEnabled { pendingCastPress = true }
            }
            world = touch
        }
        let paintHeld = paintEnabled && world?.gesture == .drag && world?.cell != nil
        let castHeld = castEnabled && world?.gesture == .longPress
        let snapshot = InputSnapshot(
            horizontal: Int8(clamping: horizontalDirection()),
            heldJump: heldZoneRecords(with: .jump) > 0,
            paintHeld: paintHeld,
            paintCell: paintHeld ? world?.cell : nil,
            castHeld: castHeld,
            castAim: castHeld ? world?.cell : nil,
            brushRadius: previous.brushRadius,
            selectedMaterial: previous.selectedMaterial,
            explosionBrushSelected: previous.explosionBrushSelected,
            jump: pendingJump,
            paintPressed: pendingPaintPressCell != nil,
            paintPressCell: pendingPaintPressCell,
            castPressed: pendingCastPress,
            paintClicks: pendingClickCells.map { InputSnapshot.PaintClick(cell: $0, material: previous.selectedMaterial) }
        )
        clearPending()
        return snapshot
    }

    /// Drops all touches and pending one-shots. Keeps the bindings, the
    /// resolver, the view size and `isSuspended`.
    public func reset() {
        touches.removeAll()
        world = nil
        clearPending()
    }

    /// Resets and drops every event until `resume()`, for example while a menu
    /// covers the view.
    public func suspend() {
        reset()
        isSuspended = true
    }

    public func resume() {
        isSuspended = false
    }

    // MARK: Events

    private func began(_ id: Int, at point: CGPoint) {
        guard Self.isFinite(point) else { return }
        remove(id)
        if let zone = zone(at: point) {
            if actions(in: zone).contains(.jump), heldZoneRecords(with: .jump) == 0 {
                pendingJump = true
            }
            touches.append(TouchRecord(id: id, role: .zone(zone)))
        } else if world == nil {
            world = WorldTouch(id: id, start: point, cell: cellResolver?(point), ticks: 0, gesture: .pending)
            touches.append(TouchRecord(id: id, role: .world))
        } else {
            touches.append(TouchRecord(id: id, role: .ignored))
        }
    }

    private func moved(_ id: Int, to point: CGPoint) {
        guard Self.isFinite(point), touches.contains(where: { $0.id == id }) else { return }
        follow(id, to: point)
    }

    /// A point that is not finite ends the touch where it last was.
    private func ended(_ id: Int, at point: CGPoint) {
        guard touches.contains(where: { $0.id == id }) else { return }
        if Self.isFinite(point) {
            follow(id, to: point)
        }
        if let touch = world, touch.id == id, touch.gesture == .pending, paintEnabled, let cell = touch.cell {
            pendingClickCells.append(cell)
        }
        remove(id)
    }

    /// Moves the world touch `id` to `point`, turning it into a drag once it is
    /// farther than the slop from where it began. Other touches do not move.
    private func follow(_ id: Int, to point: CGPoint) {
        guard var touch = world, touch.id == id else { return }
        touch.cell = cellResolver?(point)
        if touch.gesture == .pending {
            let slop = dragSlop.isFinite && dragSlop > 0 ? dragSlop : 0
            let dx = point.x - touch.start.x
            let dy = point.y - touch.start.y
            if dx * dx + dy * dy > slop * slop {
                touch.gesture = .drag
                if paintEnabled, let cell = touch.cell {
                    pendingPaintPressCell = cell
                }
            }
        }
        world = touch
    }

    /// Forgets the touch `id`; no click, and pending one-shots stay.
    private func remove(_ id: Int) {
        touches.removeAll { $0.id == id }
        if world?.id == id {
            world = nil
        }
    }

    // MARK: State

    /// The zone a point at touch-down lies in, nil outside the zones or when no
    /// action is bound to the zone.
    private func zone(at point: CGPoint) -> Zone? {
        let width = viewSize.width
        let height = viewSize.height
        guard width.isFinite, height.isFinite, width > 0, height > 0,
              point.x >= 0, point.x <= width, point.y * 10 >= height * 7, point.y <= height else { return nil }
        let zone: Zone = if point.x * 3 < width {
            .leftThird
        } else if point.x * 3 < width * 2 {
            .centerBottom
        } else {
            .rightThird
        }
        return zoneActions[zone] == nil ? nil : zone
    }

    private func actions(in zone: Zone) -> Set<InputAction> {
        zoneActions[zone] ?? []
    }

    /// How many live zone touches hold a zone that `action` is bound to.
    private func heldZoneRecords(with action: InputAction) -> Int {
        touches.filter { record in
            guard case let .zone(zone) = record.role else { return false }
            return actions(in: zone).contains(action)
        }.count
    }

    private func horizontalDirection() -> Int {
        min(max(heldZoneRecords(with: .moveRight) - heldZoneRecords(with: .moveLeft), -1), 1)
    }

    private func clearPending() {
        pendingJump = false
        pendingPaintPressCell = nil
        pendingCastPress = false
        pendingClickCells = []
    }

    private static func isFinite(_ point: CGPoint) -> Bool {
        point.x.isFinite && point.y.isFinite
    }

    // MARK: Bindings

    private func applyBindings(_ bindings: BindingStore) {
        var zones: [Zone: Set<InputAction>] = [:]
        var paint = false
        var cast = false
        for action in InputAction.allCases {
            let keys = bindings.keys(for: action, platform: .iOS)
            switch action {
            case .moveLeft, .moveRight, .jump:
                for zone in keys.compactMap(Zone.init(rawValue:)) {
                    zones[zone, default: []].insert(action)
                }
            case .paint:
                paint = keys.contains("touch:drag")
            case .cast:
                cast = keys.contains("touch:longPress")
            case .collectFluid, .pourFluid, .throwFlask, .wandNext, .wandPrevious, .brushRadiusUp,
                 .brushRadiusDown, .restart, .newRun, .pause, .toggleMap, .toggleInventory, .toggleCrafting,
                 .moveHorizontal, .aimHorizontal, .aimVertical:
                break
            }
        }
        zoneActions = zones
        paintEnabled = paint
        castEnabled = cast
    }
}
