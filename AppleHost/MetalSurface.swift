import GamePresentation
import MetalKit
import SimulationCore

struct MetalSurface {
    let device: MTLDevice
    let gameModel: GameModel
    let worldBounds: FixtureViewport.CellRange?
    let onFPS: (Double) -> Void
    let onRenderedChunks: (Int) -> Void
    let onError: (String) -> Void
    let onViewport: (FixtureViewport) -> Void
    let onPaint: (CellPosition) -> Void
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
    let onInputReset: () -> Void
    let onRestart: (() -> Void)?
    let onNewRun: (() -> Void)?
    let onCycleMaterial: ((Bool) -> Void)?
    let onToggleHUD: (() -> Void)?
    let onToggleWorldMap: (() -> Void)?
    let onHitTest: ((Int, Int) -> DisplayActionTag?)
    /// Called when hitTest returns an action tag from the Metal HUD component
    /// tree (e.g. Resume/Restart/New Run buttons on the pause overlay).
    let onActionTag: (DisplayActionTag) -> Void
    /// Called when the platform pause trigger fires (macOS Escape / iOS pause
    /// button). Toggles pause on the host.
    let onPauseToggle: (() -> Void)?
    let onBrushRadiusChanged: ((Int) -> Void)?
    let brushRadius: Int
    let onRasterizeTime: (UInt64) -> Void
    let onLightMapTime: (UInt64) -> Void
    let onFrameTime: (UInt64) -> Void
    let onUpdate: (Double) -> Void

    @MainActor
    func makeCoordinator() -> MetalRenderer {
        let renderer = MetalRenderer(
            device: device,
            onFPS: onFPS,
            onRenderedChunks: onRenderedChunks,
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
            inputView.onToggleHUD = onToggleHUD
            inputView.onToggleWorldMap = onToggleWorldMap
            inputView.onHitTest = { [weak coordinator, weak view] x, y in
                guard let coordinator = coordinator, let view = view else { return nil }
                return coordinator.hitTest(x: x, y: y, view: view)
            }
            inputView.onBrushRadiusChanged = onBrushRadiusChanged
            inputView.brushRadius = brushRadius
            inputView.onCollectFluid = onCollectFluid
            inputView.onPourFluid = onPourFluid
            inputView.onThrowFlask = onThrowFlask
            inputView.onPaint = onPaint
            inputView.onAim = onAim
            inputView.onHover = onHover
            inputView.onCastChanged = onCastChanged
            inputView.onPaintHeld = onPaintHeld
            inputView.onCastHeld = onCastHeld
            inputView.onCycleWandMaterial = onCycleWandMaterial
            inputView.onCycleWandSlot = onCycleWandSlot
            inputView.onToggleCraftingGrid = onToggleCraftingGrid
            inputView.onKeyboard = onKeyboard
            inputView.onInputReset = onInputReset
            inputView.onActionTag = onActionTag
            inputView.onPauseToggle = onPauseToggle
        }
        #else
        if let inputView = view as? InputMetalViewProtocol {
            inputView.onBrushRadiusChanged = onBrushRadiusChanged
            inputView.brushRadius = brushRadius
            inputView.onCollectFluid = onCollectFluid
            inputView.onPourFluid = onPourFluid
            inputView.onThrowFlask = onThrowFlask
            inputView.onHitTest = { [weak coordinator, weak view] x, y in
                guard let coordinator = coordinator, let view = view else { return nil }
                return coordinator.hitTest(x: x, y: y, view: view)
            }
            inputView.onActionTag = onActionTag
            inputView.onPauseToggle = onPauseToggle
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