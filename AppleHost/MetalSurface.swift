import GamePresentation
import MetalKit
import SimulationCore

struct MetalSurface {
    let device: MTLDevice
    let gameModel: GameModel
    let worldBounds: FixtureViewport.CellRange?
    let onError: (String) -> Void
    let onViewport: (FixtureViewport) -> Void
    let onPaintStroke: (CellPosition, CellPosition) -> Void
    let onAim: (CellPosition?) -> Void
    let onHover: (CellPosition?) -> Void
    let onCastChanged: (Bool) -> Void
    let onPaintHeld: (Bool, CellPosition?) -> Void
    let onCastHeld: (Bool) -> Void
    let onCycleWandMaterial: (Int) -> Void
    let onCycleWandSlot: (Int) -> Void
    let onToggleCraftingGrid: () -> Void
    let onCollectFluid: () -> Void
    let onPourFluid: () -> Void
    let onThrowFlask: () -> Void
    let onKeyboard: (GameplayControls) -> Void
    let onResignActive: () -> Void
    let onRestart: (() -> Void)?
    let onNewRun: (() -> Void)?
    let onCycleMaterial: ((Bool) -> Void)?
    /// macOS material shortcut keys `1`–`9`, `0` (the character pressed).
    let onSelectMaterialShortcut: (Character) -> Void
    /// macOS sanctuary panel keys; returns whether the panel claimed the key.
    let onPanelKey: (SanctuaryPanelKey, Bool) -> Bool
    /// Tab: opens or closes the inventory (closing the world map first).
    let onToggleInventory: (() -> Void)?
    /// Q: opens or closes the material picker.
    let onToggleMaterialPicker: (() -> Void)?
    /// `^`: opens or closes the debug panel.
    let onToggleDebugPanel: (() -> Void)?
    let onToggleWorldMap: (() -> Void)?
    /// iOS held touch control: pressed when a touch begins on its HUD button,
    /// released when that touch ends or is cancelled.
    let onTouchControl: (GameplayControl, Bool) -> Void
    /// Called when a press or touch hits an action tag in the Metal HUD
    /// component tree (`GameUI.standard`).
    let onActionTag: (DisplayActionTag) -> Void
    /// Called when the platform pause trigger fires (macOS Escape / iOS pause
    /// button). Toggles pause on the host.
    let onPauseToggle: (() -> Void)?
    /// Called when Escape is pressed (macOS) or equivalent gesture. GameModel
    /// decides whether to dismiss seed entry or toggle pause.
    let onEscape: (() -> Void)?
    let onBrushRadiusStep: ((Int) -> Void)?
    let onRasterizeTime: (UInt64) -> Void
    let onLightMapTime: (UInt64) -> Void
    let onFrameTime: (UInt64) -> Void
    let onUpdate: (Double) -> Void
    /// Called with each new Metal view and its renderer once they are wired
    /// (the representable builds a new pair whenever SwiftUI recreates it).
    var onSurfaceReady: ((InputMetalView, MetalRenderer) -> Void)? = nil

    @MainActor
    func makeCoordinator() -> MetalRenderer {
        let renderer = MetalRenderer(
            device: device,
            onError: onError,
            onViewport: onViewport,
            onRasterizeTime: onRasterizeTime,
            onLightMapTime: onLightMapTime,
            onFrameTime: onFrameTime,
            onUpdate: onUpdate,
            worldBounds: worldBounds
        )
        let seed = gameModel.currentBundle?.seed ?? 42
        renderer.setGameModel(gameModel, seed: seed)
        return renderer
    }

    @MainActor
    func configure(_ view: MTKView, coordinator: MetalRenderer) {
        view.device = device
        view.clearColor = MTLClearColor(red: 0.06, green: 0.08, blue: 0.12, alpha: 1)
        view.preferredFramesPerSecond = 60
        view.delegate = coordinator
        #if os(macOS)
        if let inputView = view as? InputMetalViewProtocol {
            inputView.onRestart = onRestart
            inputView.onNewRun = onNewRun
            inputView.onCycleMaterial = onCycleMaterial
            inputView.onToggleInventory = onToggleInventory
            inputView.onToggleMaterialPicker = onToggleMaterialPicker
            inputView.onToggleDebugPanel = onToggleDebugPanel
            inputView.onToggleWorldMap = onToggleWorldMap
            inputView.onBrushRadiusStep = onBrushRadiusStep
            inputView.onCollectFluid = onCollectFluid
            inputView.onPourFluid = onPourFluid
            inputView.onThrowFlask = onThrowFlask
            inputView.onPaintStroke = onPaintStroke
            inputView.onAim = onAim
            inputView.onHover = onHover
            inputView.onCastChanged = onCastChanged
            inputView.onPaintHeld = onPaintHeld
            inputView.onCastHeld = onCastHeld
            inputView.onCycleWandMaterial = onCycleWandMaterial
            inputView.onCycleWandSlot = onCycleWandSlot
            inputView.onToggleCraftingGrid = onToggleCraftingGrid
            inputView.onKeyboard = onKeyboard
            inputView.onResignActive = onResignActive
            inputView.onActionTag = onActionTag
            inputView.onPauseToggle = onPauseToggle
            inputView.onEscape = { [weak gameModel] in gameModel?.handleEscape() }
            if let macInputView = view as? InputMetalView {
                macInputView.accessibilityModel = gameModel
                coordinator.onDisplayStateDrawn = { [weak macInputView] in
                    macInputView?.refreshAccessibility()
                }
            }
        }
        #else
        if let inputView = view as? InputMetalViewProtocol {
            inputView.onBrushRadiusStep = onBrushRadiusStep
            inputView.onCollectFluid = onCollectFluid
            inputView.onPourFluid = onPourFluid
            inputView.onThrowFlask = onThrowFlask
            inputView.onActionTag = onActionTag
            inputView.onPauseToggle = onPauseToggle
            inputView.onEscape = { [weak gameModel] in gameModel?.handleEscape() }
            if let iosInputView = view as? InputMetalView {
                iosInputView.accessibilityRenderer = coordinator
                iosInputView.accessibilityModel = gameModel
                coordinator.onDisplayStateDrawn = { [weak iosInputView] in
                    iosInputView?.refreshAccessibility(force: false)
                }
            }
        }
        #endif
    }
}