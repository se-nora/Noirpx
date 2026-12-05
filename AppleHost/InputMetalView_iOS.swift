#if os(iOS)
import MetalKit
import GamePresentation
import SimulationCore
import SwiftUI
import UIKit

final class InputMetalView: MTKView, InputMetalViewProtocol {
    var onPaint: ((CellPosition) -> Void)?
    var onAim: ((CellPosition?) -> Void)?
    var onHover: ((CellPosition?) -> Void)?
    var onCastChanged: ((Bool) -> Void)?
    var onPaintHeld: ((Bool, CellPosition?) -> Void)?
    var onCycleWandMaterial: ((Int) -> Void)?
    var onCycleWandSlot: ((Int) -> Void)?
    var onToggleCraftingGrid: (() -> Void)?
    var onKeyboard: ((GameplayControls) -> Void)?
    var onInputReset: (() -> Void)?
    var onRestart: (() -> Void)?
    var onNewRun: (() -> Void)?
    var onToggleHUD: (() -> Void)?
    var onToggleWorldMap: (() -> Void)?
    var onHitTest: ((Int, Int) -> DisplayActionTag?)? = { _, _ in nil }
    /// Called when hitTest returns an action tag from the HUD component tree.
    var onActionTag: ((DisplayActionTag) -> Void)?
    /// Called when the platform pause trigger fires (iOS pause button).
    var onPauseToggle: (() -> Void)?
    var onCollectFluid: (() -> Void)?
    var onPourFluid: (() -> Void)?
    var onThrowFlask: (() -> Void)?
    var onBrushRadiusChanged: ((Int) -> Void)?
    var brushRadius: Int = 1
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
    }

    required init(coder: NSCoder) {
        super.init(coder: coder)
    }
    var cameraCenter = CellPosition(x: 0, y: 0)
    var worldBounds: FixtureViewport.CellRange? = nil
    var renderViewport: FixtureViewport? = nil
    var lastCell: CellPosition?
    private var activeTouch: UITouch?
    private var cycleMaterialButtonFrame: CGRect = .zero
    private var longPressRecognizer: UILongPressGestureRecognizer?
    private var twoFingerTapRecognizer: UITapGestureRecognizer?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        setupGestureRecognizers()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Update cycle material button frame for gesture targeting
        cycleMaterialButtonFrame = CGRect(
            x: bounds.maxX - 80,
            y: bounds.maxY - 80,
            width: 64,
            height: 64
        )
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
        if let elements = accessibilityOverlay.update(specs: specs, in: self) {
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
            twoFingerTapRecognizer = recognizer
            addGestureRecognizer(recognizer)
        }

        // Long press on cycle material button area to increment brush radius
        if longPressRecognizer == nil {
            let recognizer = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
            recognizer.minimumPressDuration = 0.5
            recognizer.cancelsTouchesInView = true
            longPressRecognizer = recognizer
            addGestureRecognizer(recognizer)
        }
    }

    @objc private func handleTwoFingerTap(_ recognizer: UITapGestureRecognizer) {
        onBrushRadiusChanged?(-1)
    }

    @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began else { return }
        let location = recognizer.location(in: self)
        // Check if long press is on the cycle material button area
        if cycleMaterialButtonFrame.contains(location) {
            onBrushRadiusChanged?(1)
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard activeTouch == nil, let touch = touches.first else { return }
        
        // Hit-test dispatch: check Metal HUD component tree first.
        if let renderer = delegate as? MetalRenderer {
            let point = touch.location(in: self)
            if let tag = renderer.hitTest(x: Int(point.x), y: Int(point.y), view: self) {
                onActionTag?(tag)
                return
            }
        }
        
        activeTouch = touch
        lastCell = nil
        paint(touch)
        onPaintHeld?(true, cell(for: touch))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        for sample in event?.coalescedTouches(for: touch) ?? [touch] {
            paint(sample)
        }
        onPaintHeld?(true, cell(for: touch))
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        paint(touch)
        activeTouch = nil
        lastCell = nil
        onHover?(nil)
        onPaintHeld?(false, nil)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        activeTouch = nil
        lastCell = nil
        onHover?(nil)
        onPaintHeld?(false, nil)
    }

    private func paint(_ touch: UITouch) {
        let point = touch.location(in: self)
        onHover?(cell(atX: point.x - bounds.minX, y: point.y - bounds.minY))
        paintPoint(x: point.x - bounds.minX, y: point.y - bounds.minY)
    }

    private func cell(for touch: UITouch) -> CellPosition? {
        let point = touch.location(in: self)
        return cell(atX: point.x - bounds.minX, y: point.y - bounds.minY)
    }

    private func paintCell(_ cell: CellPosition) {
        if let lastCell {
            for position in FixtureStroke.cells(from: lastCell, to: cell, radius: brushRadius) {
                onPaint?(position)
            }
        } else {
            onPaint?(cell)
        }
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
        view.onPaint = onPaint
        view.onAim = onAim
        view.onHover = onHover
        view.onCastChanged = onCastChanged
        view.onPaintHeld = onPaintHeld
        view.onCycleWandMaterial = onCycleWandMaterial
        view.onCycleWandSlot = onCycleWandSlot
        view.onToggleCraftingGrid = onToggleCraftingGrid
        view.onToggleHUD = onToggleHUD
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
        return view
    }

    func updateUIView(_ view: InputMetalView, context: Context) {
        // Update GameModel on coordinator for renderFrame, snapshot, etc.
        let seed = gameModel.currentBundle?.seed ?? 42
        context.coordinator.setGameModel(gameModel, seed: seed)
        view.onPaint = onPaint
        view.onAim = onAim
        view.onHover = onHover
        view.onCastChanged = onCastChanged
        view.onPaintHeld = onPaintHeld
        view.onCycleWandMaterial = onCycleWandMaterial
        view.onCycleWandSlot = onCycleWandSlot
        view.onToggleCraftingGrid = onToggleCraftingGrid
        view.onToggleHUD = onToggleHUD
        view.onActionTag = onActionTag
        view.onPauseToggle = onPauseToggle
        view.cameraCenter = gameModel.character?.cameraCenter ?? CellPosition(x: 0, y: 0)
        view.worldBounds = worldBounds
    }
}
#endif