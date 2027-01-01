#if os(iOS)
import MetalKit
import GamePresentation
import SimulationCore
import SwiftUI  // UIViewRepresentable conformance of MetalSurface (below)
import UIKit

final class InputMetalView: MTKView, InputMetalViewProtocol, UIGestureRecognizerDelegate {
    var onPaintStroke: ((CellPosition, CellPosition) -> Void)?
    var onAim: ((CellPosition?) -> Void)?
    var onHover: ((CellPosition?) -> Void)?
    var onCastChanged: ((Bool) -> Void)?
    var onPaintHeld: ((Bool, CellPosition?) -> Void)?
    var onCycleWandMaterial: ((Int) -> Void)?
    var onCycleWandSlot: ((Int) -> Void)?
    var onToggleCraftingGrid: (() -> Void)?
    var onKeyboard: ((GameplayControls) -> Void)?
    var onResignActive: (() -> Void)?
    var onRestart: (() -> Void)?
    var onNewRun: (() -> Void)?
    var onToggleInventory: (() -> Void)?
    var onToggleMaterialPicker: (() -> Void)?
    var onToggleDebugPanel: (() -> Void)?
    var onToggleWorldMap: (() -> Void)?
    /// Held touch control: `true` when a touch begins on its HUD button,
    /// `false` when that touch ends or is cancelled.
    var onTouchControl: ((GameplayControl, Bool) -> Void)?
    /// Called when hitTest returns an action tag from the HUD component tree.
    var onActionTag: ((DisplayActionTag) -> Void)?
    /// Called when the platform pause trigger fires (iOS pause button).
    var onPauseToggle: (() -> Void)?
    /// Called when the Escape gesture fires (iOS). Currently unused on iOS.
    var onEscape: (() -> Void)?
    var onCollectFluid: (() -> Void)?
    var onPourFluid: (() -> Void)?
    var onThrowFlask: (() -> Void)?
    var onBrushRadiusStep: ((Int) -> Void)?
    var onCastHeld: ((Bool) -> Void)?
    var onCycleMaterial: ((Bool) -> Void)?

    /// Accessibility overlay for the Metal HUD (iOS only).
    private let accessibilityOverlay = MetalAccessibilityOverlay()
    /// Renderer reference set by the host so layoutSubviews can refresh the overlay.
    weak var accessibilityRenderer: MetalRenderer?
    /// Model reference used to build accessibility specs from display state.
    weak var accessibilityModel: GameModel?

    init(frame frameRect: CGRect) {
        super.init(frame: frameRect, device: MTLCreateSystemDefaultDevice())
        isAccessibilityElement = false
        // Touch controls are held together (move while jumping, paint while moving).
        isMultipleTouchEnabled = true
    }

    required init(coder: NSCoder) {
        super.init(coder: coder)
    }
    var cameraCenter = CellPosition(x: 0, y: 0)
    var worldBounds: FixtureViewport.CellRange? = nil
    var renderViewport: FixtureViewport? = nil
    private(set) var pointerLocation: CGPoint?
    var lastCell: CellPosition?
    /// The touch painting the world (at most one).
    private var activeTouch: UITouch?
    /// Touches that began on a held touch control, and the control each holds.
    /// A control is released when its touch ends, wherever the touch moved.
    private var controlTouches: [ObjectIdentifier: GameplayControl] = [:]
    /// Touches that began on another HUD region, and the tag each hit (for
    /// drag-and-drop release dispatch).
    private var hudTouches: [ObjectIdentifier: DisplayActionTag] = [:]
    private var longPressRecognizer: UILongPressGestureRecognizer?
    private var twoFingerTapRecognizer: UITapGestureRecognizer?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        setupGestureRecognizers()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Geometry changed: force a full accessibility overlay rebuild.
        refreshAccessibility(force: true)
    }

    /// Rebuilds the accessibility elements from the renderer's last hit regions
    /// and the model's current display state. `force` bypasses signature caching
    /// (used when view geometry changes).
    func refreshAccessibility(force: Bool) {
        guard let renderer = accessibilityRenderer ?? (delegate as? MetalRenderer),
              let model = accessibilityModel,
              let state = model.displayState else {
            accessibilityElements = nil
            return
        }
        if force {
            accessibilityOverlay.invalidate()
        }
        let specs = HUDAccessibility.elementSpecs(for: renderer.lastHitRegions(in: self), state: state)
        let dispatch: (DisplayActionTag) -> Bool = { [weak self] tag in
            guard let handler = self?.onActionTag else { return false }
            handler(tag)
            return true
        }
        if let elements = accessibilityOverlay.update(specs: specs, in: self, dispatch: dispatch) {
            accessibilityElements = elements
        }
        isAccessibilityElement = false
    }

    private func setupGestureRecognizers() {
        // Two-finger tap to decrement brush radius
        if twoFingerTapRecognizer == nil {
            let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleTwoFingerTap(_:)))
            recognizer.numberOfTouchesRequired = 2
            recognizer.numberOfTapsRequired = 1
            recognizer.cancelsTouchesInView = true
            recognizer.delegate = self
            twoFingerTapRecognizer = recognizer
            addGestureRecognizer(recognizer)
        }

        // Long press on cycle material button area to increment brush radius
        if longPressRecognizer == nil {
            let recognizer = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
            recognizer.minimumPressDuration = 0.5
            recognizer.cancelsTouchesInView = true
            recognizer.delegate = self
            longPressRecognizer = recognizer
            addGestureRecognizer(recognizer)
        }
    }

    @objc private func handleTwoFingerTap(_ recognizer: UITapGestureRecognizer) {
        onBrushRadiusStep?(-1)
    }

    @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began else { return }
        // Long press on the cycle material button grows the brush.
        if hudTag(at: recognizer.location(in: self)) == .cycleMaterial {
            onBrushRadiusStep?(1)
        }
    }

    /// The long press only watches the cycle material button, and the
    /// two-finger tap only touches off the HUD, so neither cancels a held
    /// touch control or a HUD press.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        let tag = hudTag(at: touch.location(in: self))
        if gestureRecognizer === longPressRecognizer { return tag == .cycleMaterial }
        return tag == nil
    }

    /// The HUD action tag at `point` (view points), from the Metal HUD component tree.
    private func hudTag(at point: CGPoint) -> DisplayActionTag? {
        guard let renderer = delegate as? MetalRenderer else { return nil }
        return renderer.hitTest(x: Int(point.x - bounds.minX), y: Int(point.y - bounds.minY), view: self)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            // Hit-test dispatch: the Metal HUD component tree wins over the world.
            if let tag = hudTag(at: touch.location(in: self)) {
                if case .touchControl(let control) = tag {
                    controlTouches[ObjectIdentifier(touch)] = control
                    onTouchControl?(control, true)
                } else {
                    hudTouches[ObjectIdentifier(touch)] = tag
                    onActionTag?(tag)
                }
                continue
            }
            guard activeTouch == nil else { continue }
            activeTouch = touch
            lastCell = nil
            paint(touch)
            onPaintHeld?(true, cell(for: touch))
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        // A touch that began on a slider captures it: only x drives it.
        for touch in touches {
            guard let pressed = hudTouches[ObjectIdentifier(touch)], pressed.isSliderDrag else { continue }
            let x = Int(touch.location(in: self).x - bounds.minX)
            if let tag = (delegate as? MetalRenderer)?.sliderDrag(pressed, toX: x, view: self) {
                onActionTag?(tag)
            }
        }
        guard let touch = activeTouch, touches.contains(touch) else { return }
        for sample in event?.coalescedTouches(for: touch) ?? [touch] {
            paint(sample)
        }
        onPaintHeld?(true, cell(for: touch))
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            if endHUDTouch(touch, dispatchRelease: true) { continue }
            guard touch === activeTouch else { continue }
            paint(touch)
            endPaint()
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            if endHUDTouch(touch, dispatchRelease: false) { continue }
            guard touch === activeTouch else { continue }
            endPaint()
        }
    }

    /// Ends `touch` if it began on the HUD: releases the control it holds
    /// (unless another touch still holds it) or, for an ended press,
    /// dispatches the drag-and-drop release. Returns false for other touches.
    private func endHUDTouch(_ touch: UITouch, dispatchRelease: Bool) -> Bool {
        let key = ObjectIdentifier(touch)
        if let control = controlTouches.removeValue(forKey: key) {
            if !controlTouches.values.contains(control) {
                onTouchControl?(control, false)
            }
            return true
        }
        if let pressed = hudTouches.removeValue(forKey: key) {
            if dispatchRelease,
               let tag = DisplayActionTag.releaseAction(pressed: pressed, released: hudTag(at: touch.location(in: self))) {
                onActionTag?(tag)
            }
            return true
        }
        return false
    }

    private func endPaint() {
        activeTouch = nil
        lastCell = nil
        pointerLocation = nil
        onHover?(nil)
        onPaintHeld?(false, nil)
    }

    private func paint(_ touch: UITouch) {
        let point = touch.location(in: self)
        pointerLocation = CGPoint(x: point.x - bounds.minX, y: point.y - bounds.minY)
        onHover?(cell(atX: point.x - bounds.minX, y: point.y - bounds.minY))
        paintPoint(x: point.x - bounds.minX, y: point.y - bounds.minY)
    }

    private func cell(for touch: UITouch) -> CellPosition? {
        let point = touch.location(in: self)
        return cell(atX: point.x - bounds.minX, y: point.y - bounds.minY)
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

extension MetalSurface: UIViewRepresentable {
    func makeUIView(context: Context) -> InputMetalView {
        let view = InputMetalView(frame: .zero)
        view.onPaintStroke = onPaintStroke
        view.onAim = onAim
        view.onHover = onHover
        view.onCastChanged = onCastChanged
        view.onPaintHeld = onPaintHeld
        view.onCycleWandMaterial = onCycleWandMaterial
        view.onCycleWandSlot = onCycleWandSlot
        view.onToggleCraftingGrid = onToggleCraftingGrid
        view.onToggleInventory = onToggleInventory
        view.onToggleMaterialPicker = onToggleMaterialPicker
        view.onToggleDebugPanel = onToggleDebugPanel
        view.onTouchControl = onTouchControl
        view.onActionTag = onActionTag
        view.onPauseToggle = onPauseToggle
        // Seed input camera center from the character before the renderer's
        // first cameraState update; afterwards updateUIView keeps it in sync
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

    func updateUIView(_ view: InputMetalView, context: Context) {
        // Update GameModel on coordinator for renderFrame, snapshot, etc.
        let seed = gameModel.currentBundle?.seed ?? 42
        context.coordinator.setGameModel(gameModel, seed: seed)
        view.onPaintStroke = onPaintStroke
        view.onAim = onAim
        view.onHover = onHover
        view.onCastChanged = onCastChanged
        view.onPaintHeld = onPaintHeld
        view.onCycleWandMaterial = onCycleWandMaterial
        view.onCycleWandSlot = onCycleWandSlot
        view.onToggleCraftingGrid = onToggleCraftingGrid
        view.onToggleInventory = onToggleInventory
        view.onToggleMaterialPicker = onToggleMaterialPicker
        view.onToggleDebugPanel = onToggleDebugPanel
        view.onTouchControl = onTouchControl
        view.onActionTag = onActionTag
        view.onPauseToggle = onPauseToggle
        view.cameraCenter = gameModel.character?.cameraCenter ?? CellPosition(x: 0, y: 0)
        view.worldBounds = worldBounds
    }
}
#endif