#if os(macOS)
import AppKit
import Foundation
import GamePresentation
import SimulationCore

/// Turns keyboard and mouse events into one `InputSnapshot` per tick, using
/// the `keyboard` section of `BindingStore`: `key:<code>` strings for key
/// actions and `mouse:left` / `mouse:right` for paint and cast. An action with
/// no valid binding is unbound; there is no built-in key table.
///
/// One-shots are resolved when their event arrives (the pointer cell at that
/// moment) and held until the next `tick`. The caller is expected to tick
/// every simulation tick, or to call `reset()` / `suspend()` when it stops,
/// so the pending queues stay bounded.
@MainActor public final class KeyboardMouseAdapter: InputAdapter {
    public typealias MouseButton = KeyboardMouseInput.MouseButton

    public static let adapterID = "keyboard-mouse"
    public static let displayName = "Keyboard & Mouse"

    /// Maps an event point to a world cell, or nil when the point hits none.
    /// Without a resolver the pointer never has a cell.
    public var cellResolver: ((CGPoint) -> CellPosition?)?
    /// True between `suspend()` and `resume()`; events are dropped meanwhile.
    public private(set) var isSuspended = false
    /// True only while a key monitor is registered for `attach(to:)`'s window.
    public private(set) var isAttached = false

    private enum InputKind {
        case key
        case mouse
    }

    private var keyActions: [UInt16: [InputAction]] = [:]
    private var buttonActions: [MouseButton: [InputAction]] = [:]

    private var heldKeys: Set<UInt16> = []
    private var heldButtons: Set<MouseButton> = []
    private var pointerCell: CellPosition?

    private var pendingJump = false
    private var pendingPaintPressCell: CellPosition?
    private var pendingCastPress = false
    private var pendingClickCells: [CellPosition] = []
    private var pendingFluid: [FluidAction] = []
    private var pendingWandDelta = 0
    /// One entry per press, clamped one at a time in `tick`: at radius 128,
    /// +1 then -1 gives 127, which a summed delta would not.
    private var pendingRadiusSteps: [Int] = []
    private var pendingCrafting: [CraftingAction] = []
    private var pendingRunControl: RunControlRequest?

    private weak var attachedWindow: NSWindow?
    private var monitorRegistration: ScopedRegistration?
    private var resignRegistration: ScopedRegistration?

    public init(bindings: BindingStore) {
        applyBindings(bindings)
    }

    /// Replaces the lookup tables. Held keys and buttons stay held under the
    /// new bindings, without a press edge; pending one-shots are kept.
    public func updateBindings(_ bindings: BindingStore) {
        applyBindings(bindings)
    }

    public func handle(_ input: KeyboardMouseInput) {
        guard !isSuspended else { return }
        switch input {
        case let .keyDown(keyCode, isRepeat, modifiers):
            keyDown(keyCode, isRepeat: isRepeat, modifiers: modifiers)
        case let .keyUp(keyCode):
            heldKeys.remove(keyCode)
        case let .mouseDown(button, point):
            mouseDown(button, at: point)
        case let .mouseDragged(button, point):
            pointerCell = cellResolver?(point)
            heldButtons.insert(button)
        case let .mouseUp(button, point):
            pointerCell = cellResolver?(point)
            heldButtons.remove(button)
        case let .pointerMoved(point):
            pointerCell = cellResolver?(point)
        case .pointerExited:
            pointerCell = nil
        }
    }

    public func tick(previous: InputSnapshot) -> InputSnapshot {
        let paintHeld = isButtonHeld(.paint) && pointerCell != nil
        let snapshot = InputSnapshot(
            horizontal: (isKeyHeld(.moveRight) ? 1 : 0) - (isKeyHeld(.moveLeft) ? 1 : 0),
            heldJump: isKeyHeld(.jump),
            paintHeld: paintHeld,
            paintCell: paintHeld ? pointerCell : nil,
            castHeld: isButtonHeld(.cast),
            castAim: pointerCell,
            brushRadius: steppedRadius(from: previous.brushRadius),
            selectedMaterial: previous.selectedMaterial,
            explosionBrushSelected: previous.explosionBrushSelected,
            jump: pendingJump,
            paintPressed: pendingPaintPressCell != nil,
            paintPressCell: pendingPaintPressCell,
            castPressed: pendingCastPress,
            paintClicks: pendingClickCells.map { InputSnapshot.PaintClick(cell: $0, material: previous.selectedMaterial) },
            fluidActions: pendingFluid,
            wandSlotDelta: Int8(clamping: pendingWandDelta),
            craftingActions: pendingCrafting,
            runControl: pendingRunControl
        )
        clearPending()
        return snapshot
    }

    /// Drops held keys and buttons, the pointer cell and pending one-shots.
    /// Keeps the bindings, the resolver and `isSuspended`.
    public func reset() {
        heldKeys.removeAll()
        heldButtons.removeAll()
        pointerCell = nil
        clearPending()
    }

    /// Resets and drops every event until `resume()`, for example while a
    /// text field has focus.
    public func suspend() {
        reset()
        isSuspended = true
    }

    public func resume() {
        isSuspended = false
    }

    /// Feeds this window's key events to `handle` through a local monitor and
    /// resets when the window resigns key. Mouse events are not monitored: the
    /// caller forwards them, in the coordinates its `cellResolver` expects.
    /// Events are always passed on unchanged. Replaces an earlier attachment.
    public func attach(to window: NSWindow) {
        detach()
        let monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self, let window = self.attachedWindow, event.window === window,
                  let input = KeyboardMouseInput(event) else { return event }
            self.handle(input)
            return event
        }
        guard let monitor else { return }
        attachedWindow = window
        let observer = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: window, queue: .main
        ) { [weak self] _ in
            // Delivered on `queue: .main`.
            MainActor.assumeIsolated { self?.reset() }
        }
        monitorRegistration = ScopedRegistration { NSEvent.removeMonitor(monitor) }
        resignRegistration = ScopedRegistration { NotificationCenter.default.removeObserver(observer) }
        isAttached = true
    }

    /// Removes the monitor and the observer, then resets. Safe when not attached.
    public func detach() {
        monitorRegistration?.cancel()
        resignRegistration?.cancel()
        monitorRegistration = nil
        resignRegistration = nil
        attachedWindow = nil
        isAttached = false
        reset()
    }

    // MARK: Events

    private func keyDown(_ keyCode: UInt16, isRepeat: Bool, modifiers: KeyboardMouseInput.Modifiers) {
        guard modifiers.isDisjoint(with: [.control, .option, .command]) else { return }
        let wasJumpHeld = isKeyHeld(.jump)
        heldKeys.insert(keyCode)
        guard !isRepeat else { return }
        for action in keyActions[keyCode] ?? [] {
            switch action {
            case .jump:
                if !wasJumpHeld { pendingJump = true }
            case .collectFluid:
                if let cell = pointerCell { pendingFluid.append(.collect(at: cell)) }
            case .pourFluid:
                if let cell = pointerCell { pendingFluid.append(.pour(at: cell)) }
            case .throwFlask:
                if let cell = pointerCell { pendingFluid.append(.throwFlask(at: cell)) }
            case .wandNext:
                pendingWandDelta += 1
            case .wandPrevious:
                pendingWandDelta -= 1
            case .brushRadiusUp:
                pendingRadiusSteps.append(1)
            case .brushRadiusDown:
                pendingRadiusSteps.append(-1)
            case .restart:
                pendingRunControl = .restart(newSeed: false)
            case .newRun:
                pendingRunControl = .newRun(seed: nil, modifiers: [])
            case .toggleCrafting:
                pendingCrafting.append(.toggleGrid)
            case .moveLeft, .moveRight, .paint, .cast, .pause, .toggleMap, .toggleInventory,
                 .moveHorizontal, .aimHorizontal, .aimVertical:
                break
            }
        }
    }

    private func mouseDown(_ button: MouseButton, at point: CGPoint) {
        pointerCell = cellResolver?(point)
        guard !heldButtons.contains(button) else { return }
        heldButtons.insert(button)
        let actions = buttonActions[button] ?? []
        if actions.contains(.paint), let cell = pointerCell {
            pendingPaintPressCell = cell
            pendingClickCells.append(cell)
        }
        if actions.contains(.cast) {
            pendingCastPress = true
        }
    }

    // MARK: State

    private func isKeyHeld(_ action: InputAction) -> Bool {
        heldKeys.contains { keyActions[$0]?.contains(action) == true }
    }

    private func isButtonHeld(_ action: InputAction) -> Bool {
        heldButtons.contains { buttonActions[$0]?.contains(action) == true }
    }

    private func steppedRadius(from previous: UInt8) -> UInt8 {
        let maximum = Int(InputSnapshot.maxBrushRadius)
        var radius = min(max(Int(previous), 1), maximum)
        for step in pendingRadiusSteps {
            radius = min(max(radius + step, 1), maximum)
        }
        return UInt8(radius)
    }

    private func clearPending() {
        pendingJump = false
        pendingPaintPressCell = nil
        pendingCastPress = false
        pendingClickCells = []
        pendingFluid = []
        pendingWandDelta = 0
        pendingRadiusSteps = []
        pendingCrafting = []
        pendingRunControl = nil
    }

    // MARK: Bindings

    private func applyBindings(_ bindings: BindingStore) {
        var keys: [UInt16: [InputAction]] = [:]
        var buttons: [MouseButton: [InputAction]] = [:]
        for action in InputAction.allCases {
            guard let kind = Self.inputKind(of: action) else { continue }
            for binding in bindings.keys(for: action, platform: .macOS) {
                switch kind {
                case .key:
                    guard let code = Self.keyCode(binding), keys[code]?.contains(action) != true else { continue }
                    keys[code, default: []].append(action)
                case .mouse:
                    guard let button = Self.mouseButton(binding), buttons[button]?.contains(action) != true else {
                        continue
                    }
                    buttons[button, default: []].append(action)
                }
            }
        }
        keyActions = keys
        buttonActions = buttons
    }

    /// Which kind of binding drives `action` here; nil for actions this
    /// adapter leaves unmapped.
    private static func inputKind(of action: InputAction) -> InputKind? {
        switch action {
        case .moveLeft, .moveRight, .jump, .collectFluid, .pourFluid, .throwFlask, .wandNext, .wandPrevious,
             .brushRadiusUp, .brushRadiusDown, .restart, .newRun, .toggleCrafting:
            .key
        case .paint, .cast:
            .mouse
        case .pause, .toggleMap, .toggleInventory, .moveHorizontal, .aimHorizontal, .aimVertical:
            nil
        }
    }

    /// The code in `key:<code>`: ASCII digits only, within `UInt16`.
    private static func keyCode(_ binding: String) -> UInt16? {
        let prefix = "key:"
        guard binding.hasPrefix(prefix) else { return nil }
        let digits = binding.utf8.dropFirst(prefix.utf8.count)
        guard !digits.isEmpty, digits.allSatisfy({ (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }) else {
            return nil
        }
        return UInt16(String(binding.dropFirst(prefix.count)))
    }

    private static func mouseButton(_ binding: String) -> MouseButton? {
        switch binding {
        case "mouse:left": .left
        case "mouse:right": .right
        default: nil
        }
    }
}
#endif
