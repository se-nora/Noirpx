import GamePresentation
import InputAdapters
import MetalKit
import SwiftUI

/// The window content: one Metal view, edge to edge, with nothing drawn over
/// it. Every screen, the in-game HUD, and the overlays (world map, crafting,
/// wand edit, hover label, touch controls) are drawn by the Metal renderer
/// from the shared HUD tree (`GameUI.standard`); input reaches `GameModel`
/// through the view's callbacks and HUD hit-testing.
///
/// The window passes nothing; the headless host (`HeadlessHost`) passes its
/// own isolated model and receives each Metal view and its renderer through
/// `onSurfaceReady` (again whenever `renderGeneration` rebuilds them).
struct HostView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var model: GameModel
    private let onSurfaceReady: ((InputMetalView, MetalRenderer) -> Void)?
    private let device = MTLCreateSystemDefaultDevice()

    /// `model` nil: the view creates its own (once, as the window's state).
    init(model: GameModel? = nil,
         onSurfaceReady: ((InputMetalView, MetalRenderer) -> Void)? = nil) {
        _model = StateObject(wrappedValue: model ?? Self.makeWindowModel())
        self.onSurfaceReady = onSurfaceReady
    }

    /// Whether this process is the app an XCTest bundle is injected into.
    static let isXCTestHost = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    /// The `--muted` / `--sound` / `NOIRPX_MUTED` launch override, resolved
    /// once per process.
    private static let startMutedOverride = AudioRouter.startMutedOverride(
        arguments: CommandLine.arguments,
        environment: ProcessInfo.processInfo.environment,
        warn: { message in
            FileHandle.standardError.write(Data((message + "\n").utf8))
        })

    /// The folder the replays go to when `--record-replay` is a launch
    /// argument, resolved once per process; nil when recording is off or its
    /// folder setting is invalid (reported on stderr).
    private static let replayDirectory: URL? = {
        do {
            return try ReplayRecorder.launchDirectory(
                arguments: CommandLine.arguments,
                environment: ProcessInfo.processInfo.environment,
                fileManager: .default)
        } catch {
            FileHandle.standardError.write(Data("Replay recording disabled: \(error)\n".utf8))
            return nil
        }
    }()

    /// The window's own model. In an XCTest host it has no audio output and
    /// does not advance the player's title track. A new recorder per window, so
    /// two windows never share one.
    private static func makeWindowModel() -> GameModel {
        let router = AudioRouter(storage: UserDefaultsStorage(), startMuted: startMutedOverride)
        let audioEngine = AudioEngine(router: router, engineStartMode: isXCTestHost ? .disabled : .real)
        return GameModel(audioEngine: audioEngine,
                         craftAnywhere: CommandLine.arguments.contains(GameModel.craftAnywhereArgument),
                         advancesTitleTrack: !isXCTestHost,
                         replayRecorder: replayDirectory.map { ReplayRecorder(directory: $0) })
    }

    /// Whether a scene phase change is the app ceasing to be the active one.
    /// Coming back, and moving between two phases that are not active, are not.
    static func leavesActive(from old: ScenePhase, to new: ScenePhase) -> Bool {
        old == .active && new != .active
    }

    /// Every scene phase change resets the clock; leaving active also pauses.
    static func handleScenePhaseChange(from old: ScenePhase, to new: ScenePhase, model: GameModel) {
        if leavesActive(from: old, to: new) {
            model.resignActive()
        } else {
            model.resetClock()
        }
    }

    var body: some View {
        Group {
            if let device {
                MetalSurface(
                    device: device,
                    gameModel: model,
                    worldBounds: model.worldBounds,
                    onError: { model.errorMessage = $0 },
                    onViewport: { model.setViewport($0) },
                    onPaintStroke: { model.paintStroke(from: $0, to: $1) },
                    onAim: { model.setCastAim($0) },
                    onHover: { model.setHover($0) },
                    onCastChanged: { casting in
                        if casting { model.startCasting() } else { model.stopCasting() }
                    },
                    onPaintHeld: { held, cell in
                        model.setPaintHeld(held, cell: cell)
                        if held { model.updatePaintHeldCell(cell) }
                    },
                    onCastHeld: { held in model.setCastHeld(held) },
                    onCycleWandMaterial: { direction in model.cycleWandMaterial(direction) },
                    onCycleWandSlot: { direction in model.cycleWandSlot(direction) },
                    onToggleCraftingGrid: { model.toggleCraftingGrid() },
                    onCollectFluid: { model.collectFluid() },
                    onPourFluid: { model.pourFluid() },
                    onThrowFlask: { model.throwFlask() },
                    onKeyboard: { model.setKeyboard($0) },
                    onResignActive: { model.resignActive() },
                    onRestart: { model.restart() },
                    onNewRun: { model.newRun() },
                    onCycleMaterial: { model.cycleWandMaterial($0 ? 1 : -1) },
                    onSelectMaterialShortcut: { model.selectMaterialShortcut($0) },
                    onPanelKey: { model.handleSanctuaryPanelKey($0, fire: $1) },
                    onToggleInventory: { model.toggleInventory() },
                    onToggleMaterialPicker: { model.toggleMaterialPicker() },
                    onToggleDebugPanel: { model.toggleDebugPanel() },
                    onToggleWorldMap: { model.toggleWorldMap() },
                    onTouchControl: { control, pressed in model.setTouch(control, pressed: pressed) },
                    onActionTag: { tag in model.handleActionTag(tag) },
                    onPauseToggle: { model.togglePause() },
                    onEscape: { model.handleEscape() },
                    onBrushRadiusStep: { model.stepBrushRadius($0) },
                    onRasterizeTime: { model.recordRasterizeTime($0) },
                    onLightMapTime: { model.recordLightMapTime($0) },
                    onFrameTime: { model.recordFrameInterval($0) },
                    onUpdate: { timestamp in model.update(at: timestamp) },
                    onSurfaceReady: onSurfaceReady
                )
                .id(model.renderGeneration)
                .ignoresSafeArea()
            } else {
                Color(red: 0.06, green: 0.08, blue: 0.12).ignoresSafeArea()
            }
        }
        .onAppear { model.resetClock() }
        .onChange(of: scenePhase) { old, new in
            Self.handleScenePhaseChange(from: old, to: new, model: model)
        }
    }
}
