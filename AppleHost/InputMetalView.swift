import CoreGraphics
import GamePresentation
import MetalKit
import SimulationCore

/// Long edge of the live viewport in world cells.
/// Must match FixtureViewport.longEdgeCells so input cell mapping uses the
/// same scale as MetalRenderer (427 cells; input must follow).
enum LiveViewport {
    static let longEdgeCells = FixtureViewport.longEdgeCells
}

/// Common interface for platform-specific MTKView subclasses handling input.
@MainActor
protocol InputMetalViewProtocol: AnyObject {
    /// One click or drag segment in world cells; both ends are equal on the press.
    var onPaintStroke: ((CellPosition, CellPosition) -> Void)? { get set }
    var onAim: ((CellPosition?) -> Void)? { get set }
    var onHover: ((CellPosition?) -> Void)? { get set }
    var onCastChanged: ((Bool) -> Void)? { get set }
    var onPaintHeld: ((Bool, CellPosition?) -> Void)? { get set }
    var onCastHeld: ((Bool) -> Void)? { get set }
    var onCycleWandMaterial: ((Int) -> Void)? { get set }
    var onCycleWandSlot: ((Int) -> Void)? { get set }
    var onToggleCraftingGrid: (() -> Void)? { get set }
    var onKeyboard: ((GameplayControls) -> Void)? { get set }
    /// Called when the view's window stops being the key window (macOS).
    var onResignActive: (() -> Void)? { get set }
    var onRestart: (() -> Void)? { get set }
    var onNewRun: (() -> Void)? { get set }
    var onCycleMaterial: ((Bool) -> Void)? { get set }
    var onToggleInventory: (() -> Void)? { get set }
    var onToggleMaterialPicker: (() -> Void)? { get set }
    var onToggleDebugPanel: (() -> Void)? { get set }
    var onToggleWorldMap: (() -> Void)? { get set }
    /// Called when hitTest returns an action tag from the HUD component tree.
    var onActionTag: ((DisplayActionTag) -> Void)? { get set }
    /// Called when the platform pause trigger fires (macOS Escape / iOS pause
    /// button).
    var onPauseToggle: (() -> Void)? { get set }
    /// Called when the Escape key is pressed (macOS) or equivalent platform
    /// escape gesture (iOS). GameModel decides whether to dismiss seed entry or toggle pause.
    var onEscape: (() -> Void)? { get set }
    var onCollectFluid: (() -> Void)? { get set }
    var onPourFluid: (() -> Void)? { get set }
    var onThrowFlask: (() -> Void)? { get set }
    /// A size control press: +1 grows the brush one step, -1 shrinks it.
    var onBrushRadiusStep: ((Int) -> Void)? { get set }
    var cameraCenter: CellPosition { get set }
    var worldBounds: FixtureViewport.CellRange? { get set }
    var renderViewport: FixtureViewport? { get set }
    /// Where the mouse or the painting touch is, in view points from the
    /// top-left as `cell(atX:y:)` takes them; nil with no pointer on the view.
    var pointerLocation: CGPoint? { get }

    func cell(atX x: CGFloat, y: CGFloat) -> CellPosition?
}