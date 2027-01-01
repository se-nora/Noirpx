#if os(macOS)
import AppKit
import GamePresentation
import MetalKit
import SimulationCore
import SwiftUI  // NSViewRepresentable conformance of MetalSurface (below)

final class InputMetalView: MTKView, InputMetalViewProtocol {
    var onPaintStroke: ((CellPosition, CellPosition) -> Void)?
    var onAim: ((CellPosition?) -> Void)?
    var onHover: ((CellPosition?) -> Void)?
    var onCastChanged: ((Bool) -> Void)?
    var onPaintHeld: ((Bool, CellPosition?) -> Void)?
    var onCastHeld: ((Bool) -> Void)?
    var onCycleWandMaterial: ((Int) -> Void)?
    var onCycleWandSlot: ((Int) -> Void)?
    var onToggleCraftingGrid: (() -> Void)?
    var onKeyboard: ((GameplayControls) -> Void)?
    var onResignActive: (() -> Void)?
    var onRestart: (() -> Void)?
    var onNewRun: (() -> Void)?
    var onCycleMaterial: ((Bool) -> Void)?
    /// Material shortcut keys `1`–`9`, `0`: called with the character pressed.
    var onSelectMaterialShortcut: ((Character) -> Void)?
    /// Sanctuary panel keys (Return, E, G H J K L U): called with the key and
    /// whether this is its first key-down. Returns whether the panel claimed it.
    var onPanelKey: ((SanctuaryPanelKey, Bool) -> Bool)?
    var onToggleInventory: (() -> Void)?
    var onToggleMaterialPicker: (() -> Void)?
    var onToggleDebugPanel: (() -> Void)?
    var onToggleWorldMap: (() -> Void)?
    /// Called when hitTest returns an action tag from the HUD component tree.
    var onActionTag: ((DisplayActionTag) -> Void)?
    /// Called when the platform pause trigger fires (macOS Escape).
    var onPauseToggle: (() -> Void)?
    /// Called when Escape is pressed (keyCode 53).
    var onEscape: (() -> Void)?
    var onCollectFluid: (() -> Void)?
    var onPourFluid: (() -> Void)?
    var onThrowFlask: (() -> Void)?
    var onBrushRadiusStep: ((Int) -> Void)?
    /// The model whose state labels the slider accessibility elements.
    weak var accessibilityModel: GameModel?
    private let sliderAccessibility = SliderAccessibilityOverlay()

    init(frame frameRect: CGRect) {
        super.init(frame: frameRect, device: MTLCreateSystemDefaultDevice())
    }

    required init(coder: NSCoder) {
        super.init(coder: coder)
    }
    var cameraCenter = CellPosition(x: 0, y: 0)
    var worldBounds: FixtureViewport.CellRange? = nil
    var renderViewport: FixtureViewport? = nil
    private(set) var pointerLocation: CGPoint?
    var lastCell: CellPosition?
    private var keys: Set<UInt16> = []
    /// Tag hit by the current left-button press when it landed on the HUD;
    /// while set, the drag never paints the world.
    private var hudPressTag: DisplayActionTag?
    /// Set while the current right-button press began on the HUD; that press
    /// never aims or casts, wherever it is dragged or released.
    private var hudOwnsRightPress = false
    /// Material shortcut key codes (US layout): 1–9, 0.
    private static let materialShortcutKeys: [UInt16: Character] = [
        18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9", 29: "0",
    ]
    /// The debug panel key codes: 10 (ISO, the key left of 1, where German
    /// layouts put the `^` dead key) and 50 (ANSI grave left of 1; on ISO
    /// keyboards the `<` key, which has no other binding). A key typing `^`
    /// elsewhere on the layout toggles the panel too, but only when no other
    /// binding claims its key code (checked last).
    private static let debugPanelKeyCodes: Set<UInt16> = [10, 50]
    /// A, D, W, Space and the left, right and up arrows.
    private static let movementKeyCodes: Set<UInt16> = [0, 2, 13, 49, 123, 124, 126]
    private var keyMonitor: ScopedRegistration?
    private var resignObserver: ScopedRegistration?
    private var hoverTrackingArea: NSTrackingArea?

    override var acceptsFirstResponder: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        keyMonitor = nil
        resignObserver = nil
        keys.removeAll()
        hudOwnsRightPress = false
        onKeyboard?(GameplayControls())
        guard let window else { return }
        let observer = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: window, queue: .main
        ) { [weak self] _ in
            // Delivered on `queue: .main`.
            MainActor.assumeIsolated {
                self?.keys.removeAll()
                self?.hudOwnsRightPress = false
                self?.onKeyboard?(GameplayControls())
                self?.onResignActive?()
            }
        }
        resignObserver = ScopedRegistration { NotificationCenter.default.removeObserver(observer) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp], handler: { [weak self] event in
            guard let self, event.window === self.window else { return event }
            // Escape (53) - Notify GameModel to decide: dismiss seed entry or toggle pause
            if event.keyCode == 53 {
                if event.type == .keyDown && !event.isARepeat {
                    self.onEscape?()
                }
                return nil
            }
            if event.keyCode == 15 {
                if event.type == .keyDown && !event.isARepeat {
                    self.onRestart?()
                }
                return nil
            }
            // N (45) - New Run
            if event.keyCode == 45 {
                if event.type == .keyDown && !event.isARepeat {
                    self.onNewRun?()
                }
                return nil
            }
            // C (8) - Toggle crafting grid
            if event.keyCode == 8 {
                if event.type == .keyDown && !event.isARepeat {
                    self.onToggleCraftingGrid?()
                }
                return nil
            }
            // V (9) - Collect fluid
            if event.keyCode == 9 {
                if event.type == .keyDown && !event.isARepeat {
                    self.onCollectFluid?()
                }
                return nil
            }
// B (11) - Pour fluid
            if event.keyCode == 11 {
                if event.type == .keyDown && !event.isARepeat {
                    self.onPourFluid?()
                }
                return nil
            }
            // T (17) - Throw flask
            if event.keyCode == 17 {
                if event.type == .keyDown && !event.isARepeat {
                    self.onThrowFlask?()
                }
                return nil
            }
            // [ (33) and ] (30) - cycle wand slot / wand material
            if event.keyCode == 33 {
                if event.type == .keyDown && !event.isARepeat {
                    self.onCycleWandSlot?(-1)
                }
                return nil
            }
            // ] (30) - Cycle material forward
            if event.keyCode == 30 {
                if event.type == .keyDown && !event.isARepeat {
                    self.onCycleWandSlot?(1)
                }
                return nil
            }
            // F (3) - Cycle material forward (alternate)
            if event.keyCode == 3 {
                if event.type == .keyDown && !event.isARepeat {
                    self.onCycleMaterial?(true)
                }
                return nil
            }
            // Tab (48) - Toggle inventory; modifier+Tab passes through for focus traversal
            if event.keyCode == 48 {
                if event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
                    if event.type == .keyDown && !event.isARepeat {
                        self.onToggleInventory?()
                    }
                    return nil
                }
                return event
            }
            // Q (12) - Toggle material picker
            if event.keyCode == 12 {
                if event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
                    if event.type == .keyDown && !event.isARepeat {
                        self.onToggleMaterialPicker?()
                    }
                    return nil
                }
                return event
            }
            // ^ - Toggle debug panel by key code (see `debugPanelKeyCodes`).
            if Self.debugPanelKeyCodes.contains(event.keyCode) {
                if event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
                    if event.type == .keyDown && !event.isARepeat {
                        self.onToggleDebugPanel?()
                    }
                    return nil
                }
                return event
            }
            // M (46) - Toggle world map
            if event.keyCode == 46 {
                if event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
                    if event.type == .keyDown && !event.isARepeat {
                        self.onToggleWorldMap?()
                    }
                    return nil
                }
                return event
            }
            // 1–9, 0 - Select the discovered material bound to the key
            if let character = Self.materialShortcutKeys[event.keyCode],
               event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
                if event.type == .keyDown && !event.isARepeat {
                    self.onSelectMaterialShortcut?(character)
                }
                return nil
            }
            // Minus (27) / Equals (24) - Decrement / Increment brush radius
            if event.keyCode == 27 || event.keyCode == 24 {
                if event.type == .keyDown && !event.isARepeat {
                    let delta = event.keyCode == 24 ? 1 : -1
                    self.onBrushRadiusStep?(delta)
                }
                return nil
            }
            // ^ on any other key that no binding above claims (after the
            // material and brush keys, so layouts that type ^ there keep them).
            if event.charactersIgnoringModifiers == "^",
               event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
                if event.type == .keyDown && !event.isARepeat {
                    self.onToggleDebugPanel?()
                }
                return nil
            }
            // Sanctuary panel keys, claimed only while the panel shows.
            if !Self.movementKeyCodes.contains(event.keyCode),
               event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
               let character = event.charactersIgnoringModifiers?.lowercased().first,
               let key = SanctuaryPanelKey(character: character),
               self.onPanelKey?(key, event.type == .keyDown && !event.isARepeat) == true {
                return nil
            }
            guard Self.movementKeyCodes.contains(event.keyCode) else { return event }
            if event.type == .keyDown && !event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
                return event
            }
            if event.type == .keyDown { self.keys.insert(event.keyCode) }
            else { self.keys.remove(event.keyCode) }
            self.onKeyboard?(GameplayControls(
                left: self.keys.contains(0) || self.keys.contains(123),
                right: self.keys.contains(2) || self.keys.contains(124),
                jump: self.keys.contains(13) || self.keys.contains(49) || self.keys.contains(126)
            ))
            return nil
        }) {
            keyMonitor = ScopedRegistration { NSEvent.removeMonitor(monitor) }
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let area = NSTrackingArea(rect: bounds,
                                  options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        trackPointer(event)
        aim(event)
    }

    // MARK: - Accessibility (volume sliders only)

    /// Brings the slider accessibility children in line with the HUD last drawn.
    func refreshAccessibility() {
        let regions = (delegate as? MetalRenderer)?.lastHitRegions(in: self) ?? []
        refreshSliderAccessibility(regions: regions, state: { [weak self] in self?.accessibilityModel?.displayState })
    }

    /// `refreshAccessibility` with the hit regions and state supplied by the caller.
    func refreshSliderAccessibility(regions: [HitRegion], state: () -> DisplayListState?) {
        // `onActionTag` is reassigned on every SwiftUI update, so it is read at
        // call time; without a handler the step is not taken.
        let dispatch: (DisplayActionTag) -> Bool = { [weak self] tag in
            guard let handler = self?.onActionTag else { return false }
            handler(tag)
            return true
        }
        sliderAccessibility.refresh(regions: regions, state: state, in: self, dispatch: dispatch)
    }

    override func accessibilityChildren() -> [Any]? {
        sliderAccessibility.elements
    }

    override func isAccessibilityElement() -> Bool {
        !sliderAccessibility.elements.isEmpty
    }

    override func accessibilityRole() -> NSAccessibility.Role? {
        .group
    }

    /// Keeps the event's position for the renderer's brush outline. Every mouse
    /// handler calls it first, so a press the HUD takes still moves the pointer.
    private func trackPointer(_ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let y = isFlipped ? point.y - bounds.minY : bounds.maxY - point.y
        pointerLocation = CGPoint(x: point.x - bounds.minX, y: y)
    }

    /// The HUD action tag under `event`, from the Metal HUD component tree.
    private func hudTag(for event: NSEvent) -> DisplayActionTag? {
        guard let renderer = delegate as? MetalRenderer else { return nil }
        let point = convert(event.locationInWindow, from: nil)
        let y = isFlipped ? point.y - bounds.minY : bounds.maxY - point.y
        return renderer.hitTest(x: Int(point.x - bounds.minX), y: Int(y), view: self)
    }

    override func mouseDown(with event: NSEvent) {
        trackPointer(event)
        // Hit-test dispatch: the Metal HUD component tree wins over the world.
        if let tag = hudTag(for: event) {
            hudPressTag = tag
            onActionTag?(tag)
            return
        }
        hudPressTag = nil
        lastCell = nil
        paint(event)
        aim(event)
    }

    override func mouseDragged(with event: NSEvent) {
        trackPointer(event)
        // A press that began on a slider captures it: only x drives it.
        if let pressed = hudPressTag, pressed.isSliderDrag {
            let x = Int(convert(event.locationInWindow, from: nil).x - bounds.minX)
            if let tag = (delegate as? MetalRenderer)?.sliderDrag(pressed, toX: x, view: self) { onActionTag?(tag) }
            return
        }
        // A press that began on the HUD never paints, wherever it is dragged.
        guard hudPressTag == nil else { return }
        paint(event)
        aim(event)
    }

    override func mouseUp(with event: NSEvent) {
        trackPointer(event)
        if let pressed = hudPressTag {
            hudPressTag = nil
            if let tag = DisplayActionTag.releaseAction(pressed: pressed, released: hudTag(for: event)) {
                onActionTag?(tag)
            }
            return
        }
        lastCell = nil
        onPaintHeld?(false, nil)
    }

    override func mouseExited(with event: NSEvent) {
        pointerLocation = nil
        onHover?(nil)
    }

    override func rightMouseDown(with event: NSEvent) {
        trackPointer(event)
        if hudTag(for: event) != nil {
            hudOwnsRightPress = true
            return
        }
        hudOwnsRightPress = false
        aim(event)
        onCastHeld?(true)
    }

    override func rightMouseDragged(with event: NSEvent) {
        trackPointer(event)
        guard !hudOwnsRightPress else { return }
        aim(event)
    }

    override func rightMouseUp(with event: NSEvent) {
        trackPointer(event)
        if hudOwnsRightPress {
            hudOwnsRightPress = false
            return
        }
        onCastHeld?(false)
    }

    private func paint(_ event: NSEvent) {
        guard let cell = cell(for: event) else { lastCell = nil; return }
        paintCell(cell)
        onPaintHeld?(true, cell)
    }

    private func aim(_ event: NSEvent) {
        onAim?(cell(for: event))
    }

    private func cell(for event: NSEvent) -> CellPosition? {
        let point = convert(event.locationInWindow, from: nil)
        let y = isFlipped ? point.y - bounds.minY : bounds.maxY - point.y
        let cell = cell(atX: point.x - bounds.minX, y: y)
        onHover?(cell)
        return cell
    }

    private func paintCell(_ cell: CellPosition) {
        onPaintStroke?(lastCell ?? cell, cell)
        lastCell = cell
    }

    private func paintPoint(x: CGFloat, y: CGFloat) {
        guard let cell = cell(atX: x, y: y) else { lastCell = nil; return }
        paintCell(cell)
    }

    func cell(atX x: CGFloat, y: CGFloat) -> CellPosition? {
        if let rv = renderViewport {
            return InputViewport.cell(
                viewport: rv,
                worldBounds: worldBounds,
                viewX: Double(x), viewY: Double(y),
                viewWidth: Double(bounds.width), viewHeight: Double(bounds.height),
                drawableWidth: Double(drawableSize.width), drawableHeight: Double(drawableSize.height)
            )
        }
        // Pre-first-draw fallback
        guard bounds.width > 0, bounds.height > 0,
              let viewport = FixtureViewport(drawableWidth: Double(drawableSize.width),
                                             drawableHeight: Double(drawableSize.height), center: cameraCenter,
                                             longEdgeCells: LiveViewport.longEdgeCells, worldBounds: worldBounds),
              let cell = viewport.cell(atX: Double(x / bounds.width * drawableSize.width),
                                       y: Double(y / bounds.height * drawableSize.height)) else {
            return nil
        }
        return cell
    }
}

extension MetalSurface: NSViewRepresentable {
    func makeNSView(context: Context) -> InputMetalView {
        let view = InputMetalView(frame: .zero)
        view.onPaintStroke = onPaintStroke
        view.onAim = onAim
        view.onHover = onHover
        view.onCastChanged = onCastChanged
        view.onPaintHeld = onPaintHeld
        view.onCastHeld = onCastHeld
        view.onCycleWandMaterial = onCycleWandMaterial
        view.onCycleWandSlot = onCycleWandSlot
        view.onToggleCraftingGrid = onToggleCraftingGrid
        view.onKeyboard = onKeyboard
        view.onResignActive = onResignActive
        view.onRestart = onRestart
        view.onNewRun = onNewRun
        view.onCycleMaterial = onCycleMaterial
        view.onSelectMaterialShortcut = onSelectMaterialShortcut
        view.onPanelKey = onPanelKey
        view.onToggleInventory = onToggleInventory
        view.onToggleMaterialPicker = onToggleMaterialPicker
        view.onToggleDebugPanel = onToggleDebugPanel
        view.onToggleWorldMap = onToggleWorldMap
        view.onBrushRadiusStep = onBrushRadiusStep
        view.onActionTag = onActionTag
        view.onPauseToggle = onPauseToggle
        // Seed input camera center from the character before the renderer's
        // first cameraState update; afterwards updateNSView keeps it in sync
        // with the render camera (matches MetalRenderer's cameraCenter).
        view.cameraCenter = gameModel.character?.cameraCenter ?? CellPosition(x: 0, y: 0)
        view.worldBounds = worldBounds
        // Set the GameModel on the coordinator so it can access renderFrame, snapshot, etc.
        let seed = gameModel.currentBundle?.seed ?? 42
        context.coordinator.setGameModel(gameModel, seed: seed)
        configure(view, coordinator: context.coordinator)
        onSurfaceReady?(view, context.coordinator)
        return view
    }

    func updateNSView(_ view: InputMetalView, context: Context) {
        // Update GameModel on coordinator for renderFrame, snapshot, etc.
        let seed = gameModel.currentBundle?.seed ?? 42
        context.coordinator.setGameModel(gameModel, seed: seed)
        view.onPaintStroke = onPaintStroke
        view.onAim = onAim
        view.onHover = onHover
        view.onCastChanged = onCastChanged
        view.onPaintHeld = onPaintHeld
        view.onCastHeld = onCastHeld
        view.onCycleWandMaterial = onCycleWandMaterial
        view.onCycleWandSlot = onCycleWandSlot
        view.onToggleCraftingGrid = onToggleCraftingGrid
        view.onKeyboard = onKeyboard
        view.onResignActive = onResignActive
        view.onRestart = onRestart
        view.onNewRun = onNewRun
        view.onCycleMaterial = onCycleMaterial
        view.onSelectMaterialShortcut = onSelectMaterialShortcut
        view.onPanelKey = onPanelKey
        view.onToggleInventory = onToggleInventory
        view.onToggleMaterialPicker = onToggleMaterialPicker
        view.onToggleDebugPanel = onToggleDebugPanel
        view.onToggleWorldMap = onToggleWorldMap
        view.onBrushRadiusStep = onBrushRadiusStep
        view.onActionTag = onActionTag
        view.onPauseToggle = onPauseToggle
        view.accessibilityModel = gameModel
        view.cameraCenter = gameModel.character?.cameraCenter ?? CellPosition(x: 0, y: 0)
        view.worldBounds = worldBounds
    }
}
#endif