import CoreGraphics
import GamePresentation
import MetalKit
import SimulationCore

/// Long edge of the live viewport in world cells (1.5x the previous 200).
enum LiveViewport {
    static let longEdgeCells = 300
}

/// Common interface for platform-specific MTKView subclasses handling input.
protocol InputMetalViewProtocol: AnyObject {
    var onPaint: ((CellPosition) -> Void)? { get set }
    var onAim: ((CellPosition?) -> Void)? { get set }
    var onHover: ((CellPosition?) -> Void)? { get set }
    var onCastChanged: ((Bool) -> Void)? { get set }
    var onPaintHeld: ((Bool, CellPosition?) -> Void)? { get set }
    var onCastHeld: ((Bool) -> Void)? { get set }
    var onCycleWandMaterial: ((Int) -> Void)? { get set }
    var onCycleWandSlot: ((Int) -> Void)? { get set }
    var onToggleCraftingGrid: (() -> Void)? { get set }
    var onKeyboard: ((GameplayControls) -> Void)? { get set }
    var onInputReset: (() -> Void)? { get set }
    var onRestart: (() -> Void)? { get set }
    var onNewRun: (() -> Void)? { get set }
    var onCycleMaterial: ((Bool) -> Void)? { get set }
    var onToggleHUD: (() -> Void)? { get set }
    var onToggleWorldMap: (() -> Void)? { get set }
    var onCollectFluid: (() -> Void)? { get set }
    var onPourFluid: (() -> Void)? { get set }
    var onThrowFlask: (() -> Void)? { get set }
    var onBrushRadiusChanged: ((Int) -> Void)? { get set }
    var brushRadius: Int { get set }
    var cameraCenter: CellPosition { get set }
    var worldBounds: FixtureViewport.CellRange? { get set }

    func cell(atX x: CGFloat, y: CGFloat) -> CellPosition?
}