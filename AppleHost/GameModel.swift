import Combine
import os
import Foundation
import GamePersistence
import GamePresentation
import InputAdapters
import SandboxScenarios
import SimulationCore

#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// App-wide screen state. HostView switches on this to show the title screen,
/// the running cave, pause/settings overlays, the death summary, or the
/// sandbox scenario list and playback. The simulation only ticks when the
/// screen is `.playing` or `.sandbox` (`advancesSimulation`).
enum AppScreen: String, CaseIterable, Sendable {
    case title
    case playing
    case paused
    case settings
    case died
    /// Sandbox scenario list (opened from the title screen).
    case sandboxList
    /// Sandbox scenario playback: the worker steps the scenario's scripted runner.
    case sandbox

    /// Whether the worker advances ticks on this screen.
    var advancesSimulation: Bool { self == .playing || self == .sandbox }
    /// Whether this is one of the sandbox screens (list or playback).
    var isSandbox: Bool { self == .sandboxList || self == .sandbox }

    /// Whether this screen draws the run's world behind its HUD: only screens
    /// that belong to a run do. Settings shows the world when opened from such
    /// a screen (`settingsOrigin`); from the title or the sandbox list, or with
    /// no origin, it draws over black.
    func showsRunWorld(settingsOrigin: AppScreen?) -> Bool {
        switch self {
        case .title, .sandboxList:
            return false
        case .playing, .paused, .died, .sandbox:
            return true
        case .settings:
            return settingsOrigin.map { $0 != .settings && $0.showsRunWorld(settingsOrigin: nil) } ?? false
        }
    }
}

@MainActor
final class GameModel: ObservableObject {
    @Published private(set) var snapshot: SimulationSnapshot?
    @Published var errorMessage: String?
    /// `errorMessage` when the worker could not build the next level; a run
    /// start clears it.
    static let nextLevelFailureMessage = "Next level failed. Start a new run."
    @Published private(set) var renderGeneration = 0
    /// Current app screen. Defaults to `.title` on init; `.playing` only while
    /// a cave run is active. The simulation ticks only when this is `.playing`
    /// or `.sandbox` (scenario playback).
    @Published var appScreen: AppScreen = .title
    /// Where settings was opened from, so `closeSettings()` can return to the
    /// right screen (`.title` when opened from the title screen, `.paused` when
    /// opened from the pause overlay). Nil when settings is not open.
    private var settingsOrigin: AppScreen? = nil
    /// Whether the renderer draws the run's world behind the HUD on the
    /// current screen (`AppScreen.showsRunWorld(settingsOrigin:)`); when false
    /// it presents the HUD alone over black.
    var showsRunWorld: Bool { appScreen.showsRunWorld(settingsOrigin: settingsOrigin) }
    /// Whether the simulation is paused. While paused, input is not written to
    /// the worker and the worker does not advance ticks; rendering still
    /// publishes the front buffer so the pause overlay can be drawn.
    @Published var isPaused: Bool = false
    /// Seed stored on the title screen; applied when the player starts a run.
    var titleSeed: UInt64 = 42
    /// Tick of the first bundle observed for the current run (latches on the
    /// first non-empty bundle). Only drives the world-map and wall-clock
    /// re-latch in `update()`; play time is the wrapping difference from
    /// `SnapshotBundle.runStartTick`.
    private var observedStartTick: UInt64 = 0
    /// `runGeneration` of the last run frame fed to the audio listener; a
    /// change re-seeds the listener filter.
    private var listenerRunGeneration: UInt64?
    /// Seed entry keypad open state (title screen).
    @Published var seedEntryOpen: Bool = false
    /// Current seed entry value (string for display/backspace).
    @Published var seedEntryValue: String = ""
    /// Pending run modifiers selected by the player on the seed-entry screen.
    /// Reset to `.none` after the run begins.
    @Published var pendingRunModifiers: RunModifiers = .none
    /// Test-injectable date provider for daily runs. Defaults to current date.
    /// Internal so tests in the same module can override.
    var dailyDateProvider: () -> Date = { Date() }
    /// Status of each save slot (always `SaveStore.slotCount` entries):
    /// `SaveStore.slotStatuses()` with `corruptedSlotMarks` applied, refreshed
    /// on launch, picker open, save, delete, load completion, load failure and
    /// return to title.
    @Published private(set) var saveSlotStatuses: [SaveSlotStatus] = SaveSlotStatus.allEmpty
    /// Slots whose content the worker rejected. In memory only. Marks hold
    /// file-identity keys (`SlotFileIdentity.markKey`), never bytes, so no
    /// mark check reads a slot file.
    private(set) var corruptedSlotMarks = CorruptedSlotMarks()
    /// The load in flight: the identity of the slot file it opened and the
    /// store that opened it, kept to mark the slot if its content fails.
    /// `endsPaused` records `resignActive()` during the load.
    private var pendingLoad: (request: UInt64, slot: Int, identity: SlotFileIdentity, store: SaveStore,
                              endsPaused: Bool)?
    /// Slot picker overlay (load on the title screen, save in the pause
    /// menu); nil when closed.
    @Published private(set) var slotPicker: SlotPickerMode?
    /// Question open over the slot picker (overwrite confirmation); nil when
    /// closed.
    @Published private(set) var slotConfirmation: SlotConfirmation?
    /// Request bookkeeping for loads and saves (pending ids, status error).
    @Published private var requestGate = RunRequestGate()
    /// Status line shown on the title screen and pause menu. Set by a failed
    /// load or save. Cleared when a load begins or
    /// succeeds, when a save begins, when the newest save succeeds (an older
    /// save finishing late does not clear it), and when a run starts.
    var saveError: String? { requestGate.statusError }
    /// Request id of the load run start in flight (the worker run-start
    /// request that `pendingRunRequest` takes over when the load completes).
    private var loadRunStartRequest: UInt64?
    /// True while a load is in flight; nothing can start a run meanwhile.
    var isRunLoadPending: Bool { requestGate.isLoadPending }
    /// Settled load/save requests, reported after the model has handled them.
    /// Test hook; called on the main actor, last in each non-stale handler.
    enum RunRequestEvent: Equatable {
        case loadCompleted, loadFailed, saveCompleted, saveFailed
    }
    var onRunRequestSettled: ((RunRequestEvent) -> Void)?
    /// Loading-screen progress, shown by HostView until the first valid frame
    /// publishes. Non-nil only during initial launch; cleared by `update()` on
    /// first valid bundle and suppressed on R/N restart/new-run.
    @Published private(set) var loadingProgress: LoadingProgress?
    @Published var selectedMaterial: SimulationCore.Material = .sand {
        // Picking any material, also the current one, leaves the explosion brush.
        didSet { explosionBrushSelected = false }
    }
    /// Whether the brush draws explosions instead of `selectedMaterial`; off
    /// again on new run/restart.
    @Published private(set) var explosionBrushSelected = false
    /// Current brush radius (1...`BrushShape.maxRadius`); resets to 1 on new
    /// run/restart.
    @Published var brushRadius: Int = 1

    /// App version from CFBundleShortVersionString, read once at init.
    /// Fallback "unknown" when the key is absent.
    let versionString: String

    /// The source of each tick's input; `update(at:)` ticks it once per frame.
    let inputAdapter: any InputAdapter
    /// `inputAdapter` when it is the shim, which the legacy setters drive.
    private let shimInputAdapter: ShimInputAdapter?
    /// The snapshot last written to the worker, without its run control.
    private(set) var lastInputSnapshot: InputSnapshot = .empty

    /// The shim's held paint/cast state; empty with any other adapter.
    var heldInput: HeldInput { shimInputAdapter?.heldInput ?? HeldInput() }

    @Published private(set) var castAim: CellPosition?
    @Published private(set) var hoverCell: CellPosition?
    /// The pointer on the world in the frame being drawn, for the brush outline.
    /// Not published: the renderer sets it every frame before reading
    /// `displayState`.
    private var brushPointerSample: BrushPointerSample?

    /// Wand edit mode state (sanctuary only).
    @Published var wandEditMode: Bool = false

    /// The wand assembly panel while open: the run it was opened on and the
    /// chosen part ids.
    struct WandAssemblyOpen: Equatable {
        let runGeneration: UInt64
        var selection: [WandPartType: String]
    }

    @Published private(set) var wandAssembly: WandAssemblyOpen?

    /// Whether on-screen touch controls apply (iOS); macOS plays on the keyboard.
    private var usesTouchControls: Bool {
#if os(macOS)
        false
#else
        true
#endif
    }

    /// Working copy of wand slots during edit.
    @Published var wandEditBuffer: [SimulationCore.Spell?] = []
    /// Wand edit slot picked as the move source (pending until a destination
    /// slot is picked or the edit ends). Lives here, not in the renderer, so the
    /// HUD only displays it.
    @Published private(set) var wandEditSourceSlot: Int?

    /// Flask contents exposed to HUD. `[:]` when no active run.
    @Published private(set) var flaskContents: [SimulationCore.Material: Int] = [:]
    /// Flask capacity exposed to HUD. `0` when no active run.
    @Published private(set) var flaskCapacity: Int = 0

    /// Session best (in-memory only, reset on app launch): deepest level reached.
    @Published private(set) var sessionBestLevel: Int = 1
    /// Session best depth (in-memory only, reset on app launch).
    @Published private(set) var sessionBestDepth: Int = 0

    /// Showcase scenarios listed on the sandbox screen (`SandboxCatalog.appPlayable` by default).
    let sandboxCatalog: [SandboxScenario]
    /// Page of the sandbox list; the layout clamps it to the page count.
    @Published private(set) var sandboxListPage = 0
    /// Scenario being played on `.sandbox`; nil outside playback.
    @Published private(set) var sandboxScenario: SandboxScenario?
    /// Sandbox error text (invalid catalog on the list, runner failure during
    /// playback). Sandbox errors never use `errorMessage`.
    @Published private(set) var sandboxError: String?

    /// Current active wand (from front buffer).
    @Published private(set) var activeWand: Wand = Wand()
    /// Current secondary wand (from front buffer).
    @Published private(set) var secondaryWand: Wand? = nil
    /// Current mana pool (from front buffer).
    @Published private(set) var manaPool: ManaPool = ManaPool()

    // MARK: - Audio HUD mirrors

    /// Master volume (0...1). Mirrors `AudioRouter.masterVolume`; the setter
    /// forwards to the router so the next `play()` uses the new value.
    @Published var masterVolume: Float = 1.0 {
        didSet { audioRouter.setMasterVolume(masterVolume) }
    }
    /// SFX channel volume (0...1). Mirrors `AudioRouter.sfxVolume`.
    @Published var sfxVolume: Float = 1.0 {
        didSet { audioRouter.setSfxVolume(sfxVolume) }
    }
    /// Music channel volume (0...1). Mirrors `AudioRouter.musicVolume`.
    @Published var musicVolume: Float = 1.0 {
        didSet { audioRouter.setMusicVolume(musicVolume) }
    }
    /// Global mute. Mirrors `AudioRouter.isMuted`; silences all output.
    @Published var isMuted: Bool = false {
        didSet { audioRouter.setMuted(isMuted) }
    }

    /// Currently selected settings tab. Written by `.settingsTab` action tags.
    @Published var settingsTab: SettingsTab = .audio

    // MARK: - Computed properties from front buffer

    /// Current character (from front buffer).
    var character: FixtureCharacter? {
        currentBundle?.character
    }

    /// Current creatures (from front buffer).
    var creatures: [Creature] {
        currentBundle?.creatures ?? []
    }

    /// Current run gold.
    var runGold: Int {
        currentBundle?.runGold ?? 0
    }

    /// Current run kills.
    var runKills: Int {
        currentBundle?.runKills ?? 0
    }

    /// Current level.
    var level: Int {
        currentBundle?.level ?? 1
    }

    /// Current biome name.
    var biomeName: String {
        currentBundle?.biomeName ?? "surface"
    }

    /// Current sanctuary state.
    var sanctuaryState: SanctuaryState {
        currentBundle?.sanctuaryState ?? .notInSanctuary
    }

    /// Active perks.
    var activePerks: Set<PerkType> {
        currentBundle?.activePerks ?? []
    }

    /// Current health.
    var health: Int {
        currentBundle?.health ?? CaveRun.baseMaxHealth
    }

    /// Max health.
    var maxHealth: Int {
        currentBundle?.maxHealth ?? CaveRun.baseMaxHealth
    }

    /// Current levitation energy.
    var levitationEnergy: Int {
        currentBundle?.levitationEnergy ?? FixtureCharacter.maxLevitationEnergy
    }

    /// Current run outcome.
    var outcome: CaveRun.Outcome {
        currentBundle?.outcome ?? .playing
    }

    /// World bounds for viewport.
    var worldBounds: FixtureViewport.CellRange? {
        currentBundle?.worldBounds
    }

    /// Latest render frame from the simulation worker.
    @Published private(set) var renderFrame: RenderFrame?

    /// World map overlay state (presentation-only, never affects digest).
    @Published var showWorldMap: Bool = false
    /// What a streamed run's map shows. Closing the map keeps it; every run
    /// start returns to the local view.
    @Published private(set) var worldMapView: StreamedWorldMapView = .local
    /// In-game panels, each opened and closed by its own trigger while a run
    /// is played, all closed when a run starts: the inventory (Tab, `INV`),
    /// the material picker (Q, `PAL`), and the debug panel (`^`).
    @Published private(set) var inventoryOpen: Bool = false
    @Published private(set) var materialPickerOpen: Bool = false
    @Published private(set) var debugPanelOpen: Bool = false
    /// World chunks drawn in the last world frame (from the renderer), shown in
    /// the debug panel. Not published: it changes every frame and only the
    /// Metal HUD reads it.
    private(set) var renderedChunks: Int?
    /// Presented frames per second from the frame-interval telemetry median,
    /// nil before the first summary.
    var framesPerSecond: Double? {
        telemetrySummary.frameP50 > 0 ? 1_000_000 / Double(telemetrySummary.frameP50) : nil
    }
    /// Built from bundle snapshot + viewport each tick; nil when no active run.
    @Published private(set) var worldMap: WorldMap? = nil
    /// A streamed run's explored map, revealed from the clamped camera view
    /// each frame; one map per run generation. Not published: only the Metal
    /// HUD reads it, every frame.
    private(set) var streamedMapTracker = StreamedWorldMapTracker()
    /// The streamed run's map; nil outside a streamed run.
    var streamedWorldMap: StreamedWorldMap? { streamedMapTracker.map }

    /// Current seed.
    var seed: UInt64 {
        currentBundle?.seed ?? 42
    }

    /// World size (width x height).
    var worldSize: (Int, Int) {
        currentBundle?.worldSize ?? (0, 0)
    }

    /// World spawn Y (top of the cave).
    var worldSpawnY: Int {
        currentBundle?.worldSpawnY ?? 0
    }

    /// Whether current level is complete.
    var isLevelComplete: Bool {
        currentBundle?.isLevelComplete ?? false
    }

    /// Cause of death for the current run, or nil if the run is still playing.
    var causeOfDeath: String? {
        currentBundle?.causeOfDeath.map { $0.displayName }
    }

    /// Seed of the run currently observed, used to detect new runs for sim/wall ratio.
    private var currentSeed: UInt64 = 0
    /// runGeneration of the last run whose death was captured into session best.
    private var capturedDeathRunGeneration: UInt64?
    /// Set only while the current run was started by `dailyRun()`.
    private struct DailyRunProgress {
        let dateHash: Int
        var deepestDepth: Int
    }
    private var dailyRunProgress: DailyRunProgress?
    /// Run generation whose exit-band completion has already asked for the next level.
    private var levelCompleteRequestGeneration: UInt64?

    /// Last non-nil hover cell for fluid interaction when hover clears (iOS touch end).
    private var lastHoverCell: CellPosition?
    /// Simulation viewport in cells (from `setViewport`); drives world-map reveal.
    private var viewportColumns: Int?
    private var viewportRows: Int?
    /// HUD canvas size (HUD pixels, see `HUDCanvas`) from the renderer; updated every frame.
    /// Published to the Metal HUD as `DisplayListState.viewportWidth/Height`.
    private var hudCanvasWidth: Int?
    private var hudCanvasHeight: Int?
    /// Safe-area insets of that canvas (canvas pixels), published as
    /// `DisplayListState.safeAreaInsets`.
    private var hudSafeAreaInsets: HUDInsets = .zero
    /// 44 points in canvas pixels, published as `DisplayListState.minimumTouchTarget`.
    private var hudMinimumTouchTarget: Int = 44
    /// The cell at which flask actions target (hover cell or last known hover).
    private var flaskAimCell: CellPosition? {
        hoverCell ?? lastHoverCell
    }
    /// Material name under the cursor, derived from the current snapshot so it
    /// tracks changes (falling sand, burning out) without re-aiming.
    var hoveredMaterialName: String? {
        guard let cell = hoverCell, let snapshot else { return nil }
        return MaterialProbe.name(at: cell, in: snapshot)
    }

    private static var systemReduceMotionEnabled: Bool {
#if os(iOS)
        UIAccessibility.isReduceMotionEnabled
#else
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
#endif
    }

    /// Presentation state for the Metal HUD component tree.
    /// Built from front-buffer SnapshotBundle each read; also valid for title
    /// and settings screens without an active run (bundle is .empty).
    var displayState: DisplayListState? {
        let effectiveReduceMotion = HUDAccessibility.effectiveReduceMotion(
            system: systemReduceMotionProvider?() ?? Self.systemReduceMotionEnabled,
            preference: settingsStore.reducedMotion
        )
        let onMenu = appScreen == .title || appScreen == .settings || appScreen == .sandboxList
        let bundle = currentBundle
        // bundle is always non-nil (DoubleBuffer initializes to .empty). Branch on
        // appScreen rather than bundle presence so title/settings get the right fields.
        if appScreen == .sandbox {
            // Scenario playback: only the playback panel; no in-run HUD fields.
            let scenario = sandboxScenario
            let playback = bundle?.sandbox
            let finished = pendingRunRequest == nil
                && scenario != nil
                && playback?.scenarioId == scenario?.id
                && playback?.isFinished == true
            return DisplayListState.sandboxPlayback(
                SandboxPlaybackDisplay(title: scenario?.title ?? "", finished: finished, error: sandboxError),
                version: versionString,
                viewportWidth: hudCanvasWidth ?? 0,
                viewportHeight: hudCanvasHeight ?? 0,
                safeAreaInsets: hudSafeAreaInsets,
                minimumTouchTarget: hudMinimumTouchTarget,
                textScale: settingsStore.textScale,
                reducedMotion: effectiveReduceMotion,
                highContrast: settingsStore.highContrast,
                colorblindMode: settingsStore.colorblindMode
            )
        } else if onMenu {
            // Title, settings or sandbox list: no active run. Provide viewport dims,
            // save slots for Continue button, session-best values and the list.
            return DisplayListState(
                version: versionString,
                worldKind: .cave,
                seed: titleSeed,
                worldWidth: 0,
                worldHeight: 0,
                tick: 0,
                dailyBestDepth: appScreen == .title
                    ? dailyBestDepth(dateHash: Self.dateHash(for: dailyDateProvider()))
                    : 0,
                selectedMaterial: selectedMaterial,
                explosionBrushSelected: explosionBrushSelected,
                worldMap: nil,
                statusError: saveError,
                worldMapOpen: false,
                hoverLabel: nil,
                touchControls: false,
                minimumTouchTarget: hudMinimumTouchTarget,
                sanctuaryState: .notInSanctuary,
                pauseOpen: appScreen == .sandboxList ? false : isPaused,
                titleScreen: appScreen == .title,
                versionString: versionString,
                saveSlotStatuses: saveSlotStatuses,
                slotPicker: slotPicker,
                slotConfirmation: slotConfirmation,
                seedEntryOpen: seedEntryOpen,
                seedEntryValue: seedEntryValue,
                pendingRunModifiers: pendingRunModifiers,
                settingsOpen: appScreen == .settings,
                settingsTab: settingsTab,
                masterVolume: masterVolume,
                sfxVolume: sfxVolume,
                musicVolume: musicVolume,
                isMuted: isMuted,
                textScale: settingsStore.textScale,
                reducedMotion: effectiveReduceMotion,
                highContrast: settingsStore.highContrast,
                colorblindMode: settingsStore.colorblindMode,
                viewportWidth: hudCanvasWidth ?? 0,
                viewportHeight: hudCanvasHeight ?? 0,
                safeAreaInsets: hudSafeAreaInsets,
                sandboxList: appScreen == .sandboxList
                    ? SandboxListDisplay(titles: sandboxError == nil ? sandboxCatalog.map(\.title) : [],
                                         page: sandboxListPage,
                                         error: sandboxError)
                    : nil
            )
        } else if let bundle = bundle, bundle.seed != 0 {
            // Active run: map all bundle fields into display state.
            // Map CaveRun.Outcome → DisplayOutcome for the HUD status line.
            let displayOutcome: DisplayOutcome? = {
                switch bundle.outcome {
                case .playing: return .playing
                case .died: return .died
                }
            }()
            // Depth from world spawn (worldSpawnY - character Y). Character Y increases downward.
            let depth = bundle.worldSpawnY - bundle.character.position.y
            let playTime = RunRequestGate.playTimeTicks(tick: bundle.tick, runStartTick: bundle.runStartTick)
            // Player status visual flags from bundle.playerStatuses
            let playerBurning = bundle.playerStatuses[.burning] != nil
            let playerPoisoned = bundle.playerStatuses[.poisoned] != nil
            let playerFrozen = bundle.playerStatuses[.frozen] != nil
            let playerStunned = bundle.playerStatuses[.stunned] != nil
            let brushPointer = appScreen == .playing && !isPaused && loadingProgress == nil
                ? brushPointerSample.map {
                    BrushPointer($0, paintHeld: heldInput.paintHeld, paintCell: heldInput.paintCell,
                                 hoverPreview: !usesTouchControls)
                }
                : nil

            return DisplayListState(
                version: versionString,
                worldKind: bundle.runWorldKind,
                seed: bundle.seed,
                runModifiers: bundle.runModifiers,
                worldWidth: bundle.worldSize.width,
                worldHeight: bundle.worldSize.height,
                position: bundle.character.position,
                tick: bundle.tick,
                depth: depth,
                cellsToExit: bundle.cellsToExit,
                level: bundle.level,
                biomeName: bundle.biomeName,
                inStreamedSanctuary: bundle.inStreamedSanctuary,
                outcome: displayOutcome,
                health: bundle.health,
                maxHealth: bundle.maxHealth,
                energy: bundle.levitationEnergy,
                maxEnergy: bundle.character.effectiveMaxLevitationEnergy,
                runGold: bundle.runGold,
                flaskContents: bundle.flask.contents,
                flaskCapacity: bundle.flask.capacity,
                kills: bundle.runKills,
                playTimeTicks: playTime,
                causeOfDeath: bundle.causeOfDeath?.displayName,
                sessionBestLevel: sessionBestLevel,
                sessionBestDepth: sessionBestDepth,
                activePerks: bundle.activePerks,
                selectedMaterial: selectedMaterial,
                brushRadius: brushRadius,
                explosionBrushSelected: explosionBrushSelected,
                discoveredMaterials: materialDiscovery.selectable,
                wand: bundle.activeWand,
                nextWandSlot: bundle.nextWandSlotIndex,
                secondaryWand: bundle.secondaryWand,
                manaPool: ManaPool(
                    maximum: UInt8(bundle.maxMana),
                    regenerationPerTick: UInt8(bundle.activeWand.manaRegenPerTick),
                    startingMana: UInt8(bundle.mana)
                ),
                showCraftingGrid: showCraftingGrid,
                craftingAllowed: isCraftingAllowed,
                craftingGrid: craftingGrid,
                worldMap: worldMap,
                streamedWorldMap: streamedWorldMap,
                framesPerSecond: framesPerSecond,
                renderedChunks: renderedChunks,
                errorMessage: errorMessage,
                statusError: saveError,
                worldMapOpen: showWorldMap && loadingProgress == nil,
                streamedWorldMapView: worldMapView,
                inventoryOpen: inventoryOpen,
                materialPickerOpen: materialPickerOpen,
                debugPanelOpen: debugPanelOpen,
                hoverLabel: hoveredMaterialName,
                // Touch controls only while a run is being played (not paused,
                // in settings, or on the death summary).
                touchControls: usesTouchControls && appScreen == .playing,
                minimumTouchTarget: hudMinimumTouchTarget,
                sanctuaryState: bundle.sanctuaryState,
                wandEditMode: wandEditMode,
                wandEditBuffer: wandEditBuffer,
                wandEditSourceSlot: wandEditSourceSlot,
                wandAssembly: wandAssemblyDisplay(for: bundle),
                pauseOpen: isPaused,
                titleScreen: false,
                versionString: versionString,
                saveSlotStatuses: saveSlotStatuses,
                slotPicker: slotPicker,
                slotConfirmation: slotConfirmation,
                seedEntryOpen: seedEntryOpen,
                seedEntryValue: seedEntryValue,
                pendingRunModifiers: pendingRunModifiers,
                settingsOpen: appScreen == .settings,
                settingsTab: settingsTab,
                masterVolume: masterVolume,
                sfxVolume: sfxVolume,
                musicVolume: musicVolume,
                isMuted: isMuted,
                textScale: settingsStore.textScale,
                reducedMotion: effectiveReduceMotion,
                highContrast: settingsStore.highContrast,
                colorblindMode: settingsStore.colorblindMode,
                viewportWidth: hudCanvasWidth ?? 0,
                viewportHeight: hudCanvasHeight ?? 0,
                safeAreaInsets: hudSafeAreaInsets,
                playerBurning: playerBurning,
                playerPoisoned: playerPoisoned,
                playerFrozen: playerFrozen,
                playerStunned: playerStunned,
                playerStatuses: bundle.playerStatuses,
                brushPointer: brushPointer,
                bossBar: BossBarState(boss: bundle.boss, outcome: displayOutcome,
                                      sanctuaryState: bundle.sanctuaryState)
            )
        } else {
            // No active run and not on title/settings (e.g., during early init).
            return nil
        }
    }

    /// Elapsed run ticks (bundle.tick &- bundle.runStartTick), 0 when no active run.
    var playTimeTicks: UInt64 {
        guard let bundle = currentBundle else { return 0 }
        return RunRequestGate.playTimeTicks(tick: bundle.tick, runStartTick: bundle.runStartTick)
    }

    /// Returns the latest bundle from the worker's front buffer.
    var currentBundle: SnapshotBundle? {
        simulationWorker.readFront()
    }

    /// Returns the latest bundle with its publication time (`ProcessInfo.systemUptime`
    /// seconds); the renderer stamps the camera's tick arrival with it.
    var currentPublication: (bundle: SnapshotBundle, publishedAt: Double)? {
        simulationWorker.readFrontPublished()
    }

    // MARK: - Telemetry

    struct TelemetrySummary {
        var tickP50: UInt64 = 0
        var tickP95: UInt64 = 0
        var tickMax: UInt64 = 0
        var publishP50: UInt64 = 0
        var publishP95: UInt64 = 0
        var publishMax: UInt64 = 0
        /// Samples in the tick and publish windows (at most 600 each).
        var tickSampleCount: Int = 0
        var publishSampleCount: Int = 0
        var frameP50: UInt64 = 0
        var frameP95: UInt64 = 0
        var frameMax: UInt64 = 0
        var frameWorkP50: UInt64 = 0
        var frameWorkP95: UInt64 = 0
        var frameWorkMax: UInt64 = 0
        var rasterizeP50: UInt64 = 0
        var lightMapP50: UInt64 = 0
        var simWallRatio: Double = 0
    }

    @Published private(set) var telemetrySummary = TelemetrySummary()

    private var tickRing = RingBuffer<UInt64>(capacity: 600, defaultValue: 0)
    private var publishRing = RingBuffer<UInt64>(capacity: 600, defaultValue: 0)
    private var frameRing = RingBuffer<UInt64>(capacity: 600, defaultValue: 0)
    private var frameWorkRing = RingBuffer<UInt64>(capacity: 600, defaultValue: 0)
    private var rasterizeRing = RingBuffer<UInt64>(capacity: 600, defaultValue: 0)
    private var lightMapRing = RingBuffer<UInt64>(capacity: 600, defaultValue: 0)
    /// Reused each frame to take the worker's tick and publish samples.
    private var workerTimingDrain = WorkerTimingDrain()

    private var percentileScratch: [UInt64] = []
    private var updatesSinceSummary = 0

    /// Returns current monotonic time in microseconds.
    private func nowUs() -> UInt64 {
        UInt64(ProcessInfo.processInfo.systemUptime * 1_000_000)
    }

    /// Pure percentile computation matching SimBenchmark's Metrics.percentiles.
    private static func computePercentiles(values: [UInt64], scratch: inout [UInt64]) -> (p50: UInt64, p95: UInt64, max: UInt64) {
        guard !values.isEmpty else { return (0, 0, 0) }
        if scratch.count < values.count { scratch = values }
        else { scratch.replaceSubrange(0..<values.count, with: values) }
        scratch.sort()
        let count = values.count
        let p50Index = min(max(count / 2, 0), count - 1)
        let p95Index = min(max(Int(Double(count) * 0.95), 0), count - 1)
        return (scratch[p50Index], scratch[p95Index], scratch[count - 1])
    }

    /// Recomputes telemetrySummary from ring buffers (called when sample count changes).
    private func recomputeTelemetrySummary() {
        let tickVals = tickRing.elements
        let publishVals = publishRing.elements
        let frameVals = frameRing.elements
        let frameWorkVals = frameWorkRing.elements
        let rasterVals = rasterizeRing.elements
        let lightVals = lightMapRing.elements

        let (tickP50, tickP95, tickMax) = Self.computePercentiles(values: tickVals, scratch: &percentileScratch)
        let (pubP50, pubP95, pubMax) = Self.computePercentiles(values: publishVals, scratch: &percentileScratch)
        let (frameP50, frameP95, frameMax) = Self.computePercentiles(values: frameVals, scratch: &percentileScratch)
        let (frameWorkP50, frameWorkP95, frameWorkMax) = Self.computePercentiles(values: frameWorkVals, scratch: &percentileScratch)
        let (rasterP50, _, _) = Self.computePercentiles(values: rasterVals, scratch: &percentileScratch)
        let (lightP50, _, _) = Self.computePercentiles(values: lightVals, scratch: &percentileScratch)

        // Sim-vs-wall ratio: use scheduler's ratio from bundle (simulated time / wall time).
        let simWallRatio: Double = currentBundle?.simulatedToWallRatio ?? 1.0

        telemetrySummary = TelemetrySummary(
            tickP50: tickP50, tickP95: tickP95, tickMax: tickMax,
            publishP50: pubP50, publishP95: pubP95, publishMax: pubMax,
            tickSampleCount: tickRing.currentCount, publishSampleCount: publishRing.currentCount,
            frameP50: frameP50, frameP95: frameP95, frameMax: frameMax,
            frameWorkP50: frameWorkP50, frameWorkP95: frameWorkP95, frameWorkMax: frameWorkMax,
            rasterizeP50: rasterP50, lightMapP50: lightP50,
            simWallRatio: simWallRatio
        )
    }

    /// Clears all telemetry rings and counters.
    private func resetTelemetry() {
        tickRing = RingBuffer(capacity: 600, defaultValue: UInt64(0))
        publishRing = RingBuffer(capacity: 600, defaultValue: UInt64(0))
        frameRing = RingBuffer(capacity: 600, defaultValue: UInt64(0))
        frameWorkRing = RingBuffer(capacity: 600, defaultValue: UInt64(0))
        rasterizeRing = RingBuffer(capacity: 600, defaultValue: UInt64(0))
        lightMapRing = RingBuffer(capacity: 600, defaultValue: UInt64(0))
        percentileScratch.removeAll(keepingCapacity: true)
        updatesSinceSummary = 0
        telemetrySummary = TelemetrySummary()
        simulationWorker.discardTimingSamples()
    }

    /// Moves the worker's tick and publish samples recorded since the last
    /// frame into the rings. Every value is a sample, zero included.
    private func absorbWorkerTiming() {
        simulationWorker.drainTimingSamples(into: &workerTimingDrain)
        for tick in workerTimingDrain.ticks { tickRing.append(tick) }
        for publish in workerTimingDrain.publishes { publishRing.append(publish) }
    }

    /// Tick samples in the window, oldest first (for testing).
    internal var tickTimingSamplesForTesting: [UInt64] { tickRing.elements }

    /// Publish samples in the window, oldest first (for testing).
    internal var publishTimingSamplesForTesting: [UInt64] { publishRing.elements }

    /// Called by MetalRenderer to record rasterize time (µs).
    func recordRasterizeTime(_ us: UInt64) {
        rasterizeRing.append(us)
    }

    /// Called by MetalRenderer to record lightMap time (µs).
    func recordLightMapTime(_ us: UInt64) {
        lightMapRing.append(us)
    }

    /// Called by MetalRenderer to record frame interval (µs).
    func recordFrameInterval(_ us: UInt64) {
        frameRing.append(us)
    }

    func setHover(_ position: CellPosition?) {
        hoverCell = position
        if let position { lastHoverCell = position }
    }

    /// Called by MetalRenderer for every world frame; nil with no pointer on the world.
    func updateBrushPointer(_ sample: BrushPointerSample?) {
        brushPointerSample = sample
    }

    /// Materials the player has encountered (discovered). Persists across runs within a session.
    @Published private(set) var materialDiscovery = MaterialDiscovery()
    /// Every drawable material (all cases except .empty), hoisted out of the per-tick discovery path.
    private let drawableMaterials = Set(MaterialBrush.drawable)

    // Spell/Wand Crafting state (MainActor only - UI state)
    @Published private(set) var showCraftingGrid: Bool = false
    var craftingGrid: CraftingGrid = CraftingGrid()

    /// Launch argument that grants every run the `craftAnywhere` perk.
    static let craftAnywhereArgument = "--craft-anywhere"

    /// The craft sent to the worker and not yet answered, with the grid to
    /// leave once the spell is in the wand. The grid takes no input meanwhile.
    private var pendingCraft: (request: UInt64, gridAfter: CraftingGrid)?
    private var craftRequestCount: UInt64 = 0

    /// Returns true when crafting UI may be shown/toggled (`CraftingGating`).
    var isCraftingAllowed: Bool {
        guard let bundle = currentBundle else { return false }
        return CraftingGating.isAllowed(
            outcome: bundle.outcome, sanctuaryState: bundle.sanctuaryState, perks: bundle.activePerks)
    }

    /// Returns true when wand editing is allowed in sanctuary.
    var isSanctuaryWandEditAllowed: Bool {
        guard let bundle = currentBundle else { return false }
        return CraftingGating.isAllowedInSanctuary(bundle.sanctuaryState)
    }

    // Simulation worker
    internal let simulationWorker: SimulationWorker
    /// Enforces monotonic stage order and maps SimulationProgress -> LoadingProgress.
    private var progressReducer = LoadingProgressReducer()
    /// Latched true when the first valid frame has been published; suppresses
    /// any further loading-progress updates (R/N restarts, late callbacks).
    private var hasPublishedFirstFrame = false
    /// Run-start request (from `SimulationWorker.enqueueRunStart`) whose first
    /// bundle has not been seen yet. While set, `update()` ignores the front
    /// buffer, which may still hold the previous run's frame.
    private var pendingRunRequest: UInt64?

    /// Host-side audio engine: passed to `init()`, injected into the
    /// simulation worker so every new `CaveRun` receives it via
    /// `setAudioPlayback` (set before `start()` and on every run-control command).
    private let audioEngine: AudioEngine
    private let audioRouter: AudioRouter
    /// Chooses the music from the screen, the loading screen and the last
    /// accepted run frame; see `refreshMusic()`.
    private var musicDirector: MusicDirector
    /// The run frame `update(at:)` accepted last. Nil from the start of a run,
    /// load or scenario until a frame of it is accepted.
    private var acceptedMusicInput: MusicBundleInput?
    private var lastSentMusicCue: MusicCue?
    private var lastSentBedSlug: String?
    /// Finds the moments that play a stinger from the accepted run frames.
    private var musicMomentDetector = MusicMomentDetector()
    /// Settings-storage key of the title track the next launch plays.
    private static let titleTrackIndexKey = "music.titleTrackIndex"

    /// Unified settings store for graphics, controls, accessibility, and audio delegation.
    /// Created after `audioRouter` in init; `apply(on: nil)` called after audio mirror.
    let settingsStore: SettingsStore

    /// Optional provider for system reduce motion state. When nil, falls back to
    /// platform default (`UIAccessibility.isReduceMotionEnabled` / `NSWorkspace.accessibilityDisplayShouldReduceMotion`).
    /// Exposed for test injection.
    var systemReduceMotionProvider: (() -> Bool)? = nil

    /// Target tick for per-tick commands. The worker drains commands with
    /// `targetTick <= totalSteps + 1`, so the next tick to apply is one beyond
    /// the last published `totalSteps`. Run-control commands use targetTick 0.
    private var nextTargetTick: UInt64 {
        (currentBundle?.totalSteps ?? 0) + 1
    }

    /// Persisted settings and the daily best (production: `UserDefaults`).
    private let settingsStorage: SettingsStorage

    /// `audioEngine` carries its own settings storage (its router's); the
    /// headless host passes one with an in-memory router and no audio output.
    /// - Parameters:
    ///   - craftAnywhere: Grants every run the `craftAnywhere` perk
    ///     (`craftAnywhereArgument`).
    ///   - sandboxCatalog: Scenarios listed on the sandbox screen.
    ///   - startsSimulationThread: When false the worker thread is never
    ///     started; tests drive the worker with `simulationWorker.pump(steps:)`.
    ///   - advancesTitleTrack: When false the stored title track is left as it
    ///     is for the next launch.
    ///   - replayRecorder: Records the input each run consumes (the
    ///     `--record-replay` launch argument); nil records nothing.
    ///   - workerTimingClock: Microsecond clock of the worker's tick and
    ///     publish samples; must never decrease. Tests pass a fixed clock.
    ///   - inputAdapter: The source of each tick's input; nil uses a
    ///     `ShimInputAdapter` with the default bindings, which the legacy
    ///     input setters drive.
    ///   - startingRunCache: Serves the Cave Runs the worker starts; the game
    ///     passes none, so it generates every run.
    init(settingsStorage: SettingsStorage = UserDefaultsSettingsStorage(),
         audioEngine: AudioEngine = AudioEngine(),
         sandboxCatalog: [SandboxScenario] = SandboxCatalog.appPlayable,
         startsSimulationThread: Bool = true,
         craftAnywhere: Bool = false,
         advancesTitleTrack: Bool = true,
         replayRecorder: ReplayRecorder? = nil,
         workerTimingClock: @escaping @Sendable () -> UInt64 = SimulationWorker.uptimeMicroseconds,
         inputAdapter: (any InputAdapter)? = nil,
         startingRunCache: StartingRunCache? = nil) {
        // No loading screen at launch: the app opens on the title screen and
        // no world is generated until a run starts (see `beginRunLoading`).

        let adapter = inputAdapter ?? ShimInputAdapter(bindings: .defaults)
        self.inputAdapter = adapter
        self.shimInputAdapter = adapter as? ShimInputAdapter
        self.settingsStorage = settingsStorage
        // The title track alternates between launches.
        let titleIndex = settingsStorage.integer(forKey: Self.titleTrackIndexKey) == 1 ? 1 : 0
        if advancesTitleTrack {
            settingsStorage.set(1 - titleIndex, forKey: Self.titleTrackIndexKey)
        }
        self.musicDirector = MusicDirector(titleIndex: titleIndex)
        self.audioEngine = audioEngine
        self.sandboxCatalog = sandboxCatalog
        self.audioRouter = audioEngine.router
        self.settingsStore = SettingsStore(storage: settingsStorage, audioRouter: audioRouter)
        self.simulationWorker = SimulationWorker(replayRecorder: replayRecorder,
                                                 timingClock: workerTimingClock,
                                                 startingRunCache: startingRunCache)
        self.versionString = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"

        #if os(macOS)
        if TestWatch.isEnabled { TestWatch.watch(simulationWorker.doubleBuffer) }
        #endif

        // Inject audio engine into worker BEFORE starting, so the first run gets it.
        simulationWorker.setAudioPlayback(audioEngine)
        simulationWorker.setAudioOcclusionSink(audioEngine)
        if craftAnywhere {
            simulationWorker.grantCraftAnywhere()
        }
        simulationWorker.onCraftSettled = { [weak self] request, delivered in
            Task { @MainActor in
                self?.craftSettled(request: request, delivered: delivered)
            }
        }
        simulationWorker.setProgressCallback { [weak self] simProgress in
            Task { @MainActor in
                self?.handleSimulationProgress(simProgress)
            }
        }
        // Worker callbacks run on the worker thread: turn the Error into a
        // String there, then hop to the main actor where all request state lives.
        simulationWorker.onSaveCompleted = { [weak self] request, slot, _ in
            Task { @MainActor in
                self?.handleSaveCompleted(request: request, slot: slot)
            }
        }
        simulationWorker.onSaveFailed = { [weak self] request, slot, error in
            let message = RunPersistenceMessages.message(operation: .save, slot: slot, error: error)
            Task { @MainActor in
                self?.handleSaveFailed(request: request, message: message)
            }
        }
        simulationWorker.onRunSavesDeleted = { [weak self] _, failureMessage in
            Task { @MainActor in
                self?.handleRunSavesDeleted(failureMessage: failureMessage)
            }
        }
        simulationWorker.onLoadCompleted = { [weak self] request, _, streamedStart in
            Task { @MainActor in
                self?.handleLoadCompleted(request: request, loadedStreamedStart: streamedStart)
            }
        }
        simulationWorker.onLoadFailed = { [weak self] request, slot, error in
            let message = RunPersistenceMessages.message(operation: .load, slot: slot, error: error)
            let kind = RunLoadFailureKind(error)
            Task { @MainActor in
                self?.handleLoadFailed(request: request, slot: slot, message: message, kind: kind)
            }
        }
        simulationWorker.onSandboxFailed = { [weak self] id, message in
            Task { @MainActor in
                guard let self, self.appScreen == .sandbox, self.sandboxScenario?.id == id else { return }
                self.endRunLoading()
                self.sandboxError = message
            }
        }
        simulationWorker.onNextLevelFailed = { [weak self] generation in
            Task { @MainActor in
                self?.handleNextLevelFailed(runGeneration: generation)
            }
        }
        // On the publishing thread, copy this tick's camera events into the
        // lock-protected queue. Captures only the queue: neither the bundle nor
        // the model outlives the call.
        let cameraEvents = pendingCameraEvents
        simulationWorker.onBundlePublished = { @Sendable bundle in
            cameraEvents.enqueueCameraEvents(of: bundle)
        }
        if startsSimulationThread {
            simulationWorker.start()
        }
        refreshSaveSlots()

        // Mirror persisted audio state into HUD-published properties.
        masterVolume = audioRouter.masterVolume
        sfxVolume = audioRouter.sfxVolume
        musicVolume = audioRouter.musicVolume
        isMuted = audioRouter.isMuted

        // Graphics sink is nil because MetalRenderer does not exist yet;
        // audio is already mirrored above.
        settingsStore.apply(on: nil)

        // Do not auto-start a run at launch: appScreen stays at .title until the
        // player starts from the title screen. The worker is running but paused.
        appScreen = .title
        refreshMusic()
    }

    /// Called from SimulationWorker's progressCallback on the worker thread.
    /// Hops to main thread, applies reducer, publishes LoadingProgress.
    /// Suppressed after first valid frame (hasPublishedFirstFrame).
    private func handleSimulationProgress(_ sim: SimulationProgress) {
        guard !hasPublishedFirstFrame else { return }
        let creaturesJustCompleted = sim.stage == .creaturePlacement &&
            (sim.current ?? 0) == (sim.total ?? -1) && (sim.total ?? 0) > 0
        DispatchQueue.main.async { [weak self] in
            guard let self = self, !self.hasPublishedFirstFrame else { return }
            if let p = self.progressReducer.apply(sim) {
                self.loadingProgress = p
            }
            if sim.stage == .error {
                self.errorMessage = sim.message ?? "Initialization failed"
            }
            if creaturesJustCompleted {
                // Host-side audio stage (best-effort text; AudioEngine preloads in parallel)
                if let audio = self.progressReducer.applyAudioStage(message: "Loading audio…") {
                    self.loadingProgress = audio
                }
            }
        }
    }

    /// The worker could not build the next level: the run stays latched at the
    /// exit or in its sanctuary, so show the error once. A report for a run
    /// already replaced (a run start pending or applied) is dropped.
    private func handleNextLevelFailed(runGeneration: UInt64) {
        guard pendingRunRequest == nil, currentBundle?.runGeneration == runGeneration else { return }
        errorMessage = Self.nextLevelFailureMessage
    }

/// Thread-safe queue of camera events: one entry per published tick that
/// carries events, added on the publishing thread and drained on the main actor
/// by the renderer in draw(). Uses OSAllocatedUnfairLock for low-overhead
/// synchronization between the two.
/// Unbounded retention: capacity is effectively unlimited (bounded only by memory).
/// Overflow policy: events are never dropped; this is a deliberate choice to
/// guarantee exactly-once delivery. If memory pressure is a concern, the
/// renderer can drain more aggressively by calling drainPendingCameraEvents
/// at display rate.
private final class CameraEventQueue: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock()
    private var events: [(tick: UInt64, events: [CameraEvent], targetCenter: SIMD2<Float>, zoom: Float, runGeneration: UInt64)] = []
    
    func enqueueCameraEvents(of bundle: SnapshotBundle) {
        guard let renderFrame = bundle.renderFrame, !renderFrame.camera.events.isEmpty else { return }
        let entry = (tick: renderFrame.tick, events: renderFrame.camera.events,
                     targetCenter: renderFrame.camera.targetCenter, zoom: renderFrame.camera.zoom,
                     runGeneration: bundle.runGeneration)
        lock.lock()
        self.events.append(entry)
        lock.unlock()
    }
    
    func drain(for runGeneration: UInt64) -> [(tick: UInt64, events: [CameraEvent], targetCenter: SIMD2<Float>, zoom: Float)] {
        lock.lock()
        let matching = self.events.filter { $0.runGeneration == runGeneration }
        self.events = self.events.filter { $0.runGeneration != runGeneration }
        lock.unlock()
        return matching.map { (tick: $0.tick, events: $0.events, targetCenter: $0.targetCenter, zoom: $0.zoom) }
    }
}

private let pendingCameraEvents = CameraEventQueue()

/// Drains and returns all pending camera events for the given run generation (called by renderer on MainActor).
/// Events from other generations stay queued.
@MainActor
func drainPendingCameraEvents(for runGeneration: UInt64) -> [(tick: UInt64, events: [CameraEvent], targetCenter: SIMD2<Float>, zoom: Float)] {
    return pendingCameraEvents.drain(for: runGeneration)
}


    /// Updates the HUD canvas size, its safe-area insets, and the 44 pt touch
    /// target in canvas pixels from the renderer (called every frame).
    func updateHUDCanvas(width: Int, height: Int, safeAreaInsets: HUDInsets, minimumTouchTarget: Int = 44) {
        hudCanvasWidth = width
        hudCanvasHeight = height
        hudSafeAreaInsets = safeAreaInsets
        hudMinimumTouchTarget = minimumTouchTarget
    }

    /// Opens or closes the inventory (Tab key, `INV` button). With the world
    /// map open it closes the map and opens the inventory. Only while a run is
    /// played, so a Tab pressed on a menu does not carry into the next run.
    func toggleInventory() {
        guard appScreen == .playing else { return }
        if showWorldMap {
            showWorldMap = false
            inventoryOpen = true
        } else {
            inventoryOpen.toggle()
        }
    }

    /// Opens or closes the material picker (Q key, `PAL` button) while a run is played.
    func toggleMaterialPicker() {
        guard appScreen == .playing else { return }
        materialPickerOpen.toggle()
    }

    /// Opens or closes the debug panel (`^` key) while a run is played.
    func toggleDebugPanel() {
        guard appScreen == .playing else { return }
        debugPanelOpen.toggle()
    }

    /// Opens or closes the explored world map (M key, map button). Independent
    /// of the other panels.
    func toggleWorldMap() {
        guard !appScreen.isSandbox else { return }
        showWorldMap.toggle()
    }

    /// Switches an open streamed map between the area around the character and
    /// the whole world (the map's view button).
    func toggleWorldMapView() {
        guard showWorldMap, streamedWorldMap != nil else { return }
        worldMapView = worldMapView == .local ? .world : .local
    }

    /// Records how many world chunks the renderer drew this frame (debug panel).
    func recordRenderedChunks(_ count: Int) {
        renderedChunks = count
    }

    /// Selects the drawable material bound to shortcut key `character`
    /// (`1`–`9`, `0`), if the player has discovered it.
    func selectMaterialShortcut(_ character: Character) {
        guard let material = MaterialBrush.material(forShortcut: character),
              materialDiscovery.selectable.contains(material) else { return }
        selectedMaterial = material
    }

    deinit {
        simulationWorker.stop()
    }

    /// Streamed start chosen on the title screen, kept by in-game New Run
    /// until the title screen or a load replaces it.
    private var activeStreamedStart: StreamedRun.Start?

    /// Restarts the cave run (R key). On scenario playback it replays the
    /// scenario from tick 0 instead; on the sandbox list it does nothing.
    /// - Parameter newSeed: When true the cave run restarts on a new seed.
    func restart(newSeed: Bool = false) {
        switch appScreen {
        case .sandbox:
            restartSandbox()
            return
        case .sandboxList:
            return
        case .title, .playing, .paused, .settings, .died:
            break
        }
        guard requestGate.beginRunStart() else { return }
        beginRunReset()
        setAppScreen(.playing)
        beginRunLoading(.restart(newSeed: newSeed))
        refreshMusic()
    }

    func newRun(seed: UInt64? = nil, modifiers: RunModifiers = .none) {
        guard !appScreen.isSandbox else { return }
        guard requestGate.beginRunStart() else { return }
        beginRunReset()
        setAppScreen(.playing)
        // The launch setting forces every new run into the streamed world.
        if let start = settingsStore.streamedRunStart ?? activeStreamedStart {
            beginRunLoading(.newStreamedRun(seed: seed, start: start))
        } else {
            beginRunLoading(.newRun(seed: seed, modifiers: modifiers))
        }
        refreshMusic()
    }

    /// Per-run UI and input state reset shared by new run, restart, a
    /// completed load and a scenario start: every run starts unpaused with its
    /// panels closed.
    private func beginRunReset() {
        finishDailyRun()
        brushRadius = 1
        explosionBrushSelected = false
        resetInput()
        isPaused = false
        settingsOrigin = nil
        slotPicker = nil
        slotConfirmation = nil
        closeSeedEntry()
        showWorldMap = false
        worldMapView = .local
        showCraftingGrid = false
        pendingCraft = nil
        inventoryOpen = false
        materialPickerOpen = false
        debugPanelOpen = false
        if errorMessage == Self.nextLevelFailureMessage { errorMessage = nil }
        worldMap = nil
        streamedMapTracker.reset()
        musicMomentDetector.reset()
        musicDirector.startNewRun()
        runWallStart = 0
    }

    /// Shows the loading screen and enqueues a run-start command. The screen
    /// stays up (driven by worker progress callbacks) until `update()` sees the
    /// first valid bundle published for this request.
    private func beginRunLoading(_ command: SimulationCommand, message: String = "Generating world…") {
        hasPublishedFirstFrame = false
        progressReducer.dismiss()
        loadingProgress = LoadingProgress(
            stage: .worldGen, current: 0, total: 4,
            message: message
        )
        pendingRunRequest = simulationWorker.enqueueRunStart(command)
        acceptedMusicInput = nil
    }

    /// Hides the loading screen without waiting for a frame (e.g. load failed).
    private func endRunLoading() {
        hasPublishedFirstFrame = true
        pendingRunRequest = nil
        progressReducer.dismiss()
        loadingProgress = nil
    }

    // MARK: - Sandbox

    /// Opens the sandbox scenario list from the title screen. An invalid
    /// catalog shows its validation error instead of the entries. Ignored
    /// while a load is pending, like every other way to start a run.
    func openSandboxList() {
        guard appScreen == .title, !requestGate.isLoadPending else { return }
        closeSeedEntry()
        slotPicker = nil
        slotConfirmation = nil
        isPaused = false
        sandboxListPage = 0
        do {
            try SandboxCatalog.validate(sandboxCatalog)
            sandboxError = nil
        } catch {
            sandboxError = String(describing: error)
        }
        setAppScreen(.sandboxList)
        refreshMusic()
    }

    /// Plays catalog entry `index` from tick 0. The start is enqueued before
    /// the screen unpauses the worker, so no cave-run tick runs in between.
    func startSandbox(index: Int) {
        guard appScreen == .sandboxList, sandboxError == nil,
              sandboxCatalog.indices.contains(index) else { return }
        let scenario = sandboxCatalog[index]
        sandboxScenario = scenario
        beginRunReset()
        beginRunLoading(.startSandbox(scenario), message: "Loading scenario…")
        setAppScreen(.sandbox)
        refreshMusic()
    }

    /// Replays the current scenario from tick 0 (R key, Restart button).
    func restartSandbox() {
        guard appScreen == .sandbox, let scenario = sandboxScenario else { return }
        sandboxError = nil
        beginRunLoading(.startSandbox(scenario), message: "Loading scenario…")
        refreshMusic()
    }

    /// Leaves the sandbox list or playback for the title screen. `.endSandbox`
    /// is queued after any pending start, and the worker drains commands before
    /// stepping, so the scenario runner never ticks again.
    private func leaveSandbox() {
        guard appScreen.isSandbox else { return }
        simulationWorker.enqueueCommand(.endSandbox, targetTick: 0)
        sandboxScenario = nil
        sandboxError = nil
        resetInput()
        returnToTitle()
        refreshMusic()
    }

    /// Sandbox action tags handled on the sandbox screens; every other tag is
    /// ignored there.
    private static func isSandboxControl(_ tag: DisplayActionTag) -> Bool {
        switch tag {
        case .sandboxScenario, .sandboxPage, .sandboxBack, .sandboxRestart, .sandboxToTitle:
            return true
        default:
            return false
        }
    }

    /// Requests the next level once the run latches completion at the exit band;
    /// `update(at:)` calls it once per run generation.
    private func nextLevel() {
        releaseHeldInput()
        if errorMessage == Self.nextLevelFailureMessage { errorMessage = nil }
        simulationWorker.enqueueCommand(.nextLevel, targetTick: 0)
    }

    /// Core-owned purchase API for sanctuary shop offers.
    func purchaseSanctuaryOffer(_ id: String) {
        simulationWorker.enqueueCommand(.purchaseSanctuaryOffer(offerId: id), targetTick: 0)
    }

    /// Core-owned take of the sanctuary's free perk.
    func takeSanctuaryPerk(_ perk: PerkType) {
        simulationWorker.enqueueCommand(.takeSanctuaryPerk(perk), targetTick: 0)
    }

    /// Core-owned one-time reroll of the sanctuary shop's unsold offers.
    func rerollSanctuaryShop() {
        simulationWorker.enqueueCommand(.rerollSanctuaryShop, targetTick: 0)
    }

    /// Sanctuary panel keys. While the panel shows it claims its keys, whether
    /// or not the key has anything to act on.
    /// - Parameter fire: true on the key's first key-down; repeats and releases
    ///   are claimed without acting.
    /// - Returns: false when the panel is hidden.
    func handleSanctuaryPanelKey(_ key: SanctuaryPanelKey, fire: Bool) -> Bool {
        guard let state = displayState, SanctuaryPanelComponent.isShown(for: state) else { return false }
        if fire, let tag = SanctuaryPanelComponent.actionTag(for: key, state: state) {
            handleActionTag(tag)
        }
        return true
    }

    /// Exits the sanctuary, generating the actual next level.
    func exitSanctuary() {
        releaseHeldInput()
        if wandEditMode {
            discardWandEdit()
        }
        wandAssembly = nil
        if errorMessage == Self.nextLevelFailureMessage { errorMessage = nil }
        simulationWorker.enqueueCommand(.exitSanctuary, targetTick: 0)
    }

    // MARK: - Wand assembly

    /// Whether `open` belongs to the run of `bundle`, still in its sanctuary.
    private func isCurrent(_ open: WandAssemblyOpen, in bundle: SnapshotBundle) -> Bool {
        open.runGeneration == bundle.runGeneration
            && CraftingGating.isAllowedInSanctuary(bundle.sanctuaryState)
    }

    private func wandAssemblyDisplay(for bundle: SnapshotBundle) -> WandAssemblyDisplay? {
        guard let open = wandAssembly, isCurrent(open, in: bundle) else { return nil }
        return WandAssemblyDisplay(carried: bundle.carriedParts, selection: open.selection,
                                   currentWand: bundle.activeWand, baseSeed: bundle.seed,
                                   fasterManaRegen: bundle.activePerks.contains(.fasterManaRegen))
    }

    /// The assembly panel's content while it is on screen; nil when it is closed
    /// or covered, so its tags and Escape then do nothing to it.
    private var shownWandAssembly: WandAssemblyDisplay? {
        guard let state = displayState, WandAssemblyPanelComponent.isShown(for: state) else { return nil }
        return state.wandAssembly
    }

    private func openWandAssembly() {
        guard pendingCraft == nil, !wandEditMode, isSanctuaryWandEditAllowed,
              let bundle = currentBundle else { return }
        wandAssembly = WandAssemblyOpen(runGeneration: bundle.runGeneration,
                                        selection: WandAssembly.defaultSelection(carried: bundle.carriedParts))
    }

    private func cycleWandAssemblyPart(_ type: WandPartType) {
        guard let display = shownWandAssembly, let bundle = currentBundle else { return }
        wandAssembly?.selection = WandAssembly.cycled(display.selection, type: type, carried: bundle.carriedParts)
    }

    /// Asks the worker to assemble the previewed parts and closes the panel.
    private func confirmWandAssembly() {
        guard let display = shownWandAssembly, case .ready(let plan) = display.preview else { return }
        let ids = plan.consumedPartIds
        simulationWorker.enqueueCommand(.assembleWand(coreId: ids[0], gripId: ids[1], emitterId: ids[2]),
                                        targetTick: 0)
        wandAssembly = nil
    }

    private func cancelWandAssembly() {
        guard shownWandAssembly != nil else { return }
        wandAssembly = nil
    }

    // MARK: - Save / load / delete

    /// Refreshes `saveSlotStatuses` from `SaveStore.slotStatuses()`, listing
    /// marked slots as corrupted. Called on launch, picker open, and after
    /// every save/delete/load.
    func refreshSaveSlots() {
        saveSlotStatuses = corruptedSlotMarks.apply(
            to: SaveStore.effectiveShared.slotStatuses(), currentContent: slotMarkKey
        )
    }

    /// The mark key of `slot`'s data file right now, from a stat; nil when the
    /// file is missing or cannot be stat'ed.
    private func slotMarkKey(_ slot: Int) -> Data? {
        SaveStore.effectiveShared.slotFileIdentity(slot: slot)?.markKey
    }

    /// Requests a save of the current run to `slot` (1...3). Writes bytes
    /// via `SaveStore` on the worker; the worker's save callback settles the
    /// request. With `quitOnSuccess`, only that request's own success returns
    /// to the title (a second pending Save & Quit is ignored). Does nothing on
    /// the sandbox screens.
    func saveRun(slot: Int, quitOnSuccess: Bool = false) {
        guard !appScreen.isSandbox else { return }
        releaseHeldInput()
        guard let id = requestGate.beginSave(quitOnSuccess: quitOnSuccess) else { return }
        simulationWorker.enqueueCommand(.saveRun(slot: slot, request: id), targetTick: 0)
    }

    /// Loads the run from `slot` (1...3): opens and checks the slot via
    /// `SaveStore.openPayload(slot:)`, reading only its header, size and
    /// sidecar here, then enqueues `loadRunFromSlot(payload:request:)`; the
    /// worker reads the save bytes. Throws when the slot does not open, with
    /// the seed entry left as it was. The screen does not change here:
    /// `handleLoadCompleted` switches to `.playing` (or `.paused`, after
    /// `resignActive()`) once the worker reports the load, and
    /// `handleLoadFailed` leaves it alone.
    /// Ignored while another load is pending and on the sandbox screens.
    func loadRun(slot: Int) throws {
        guard !appScreen.isSandbox, !requestGate.isLoadPending else { return }
        releaseHeldInput()
        let store = SaveStore.effectiveShared
        let payload: SlotPayload
        switch try store.openPayload(slot: slot) {
        case .opened(let opened):
            payload = opened
        case .empty:
            throw SaveStoreError.missingFile("slot_\(slot).nrsv")
        case .corrupted(let error):
            throw error
        }
        closeSeedEntry()
        guard let id = requestGate.beginLoad() else { return }
        pendingLoad = (request: id, slot: slot, identity: payload.identity, store: store, endsPaused: false)
        // Must go through enqueueRunStart: the worker marks a load as a run
        // start. The gate's ids and the worker's run-start counter are separate.
        loadRunStartRequest = simulationWorker.enqueueRunStart(
            .loadRunFromSlot(payload: payload, request: id)
        )
        acceptedMusicInput = nil
        refreshMusic()
    }

    /// The worker loaded the run: switch to the loaded run's frames. New Run
    /// keeps the loaded run's kind: `loadedStreamedStart` is the start of a
    /// loaded streamed run, nil for a Cave Run.
    @MainActor
    private func handleLoadCompleted(request: UInt64, loadedStreamedStart: StreamedRun.Start?) {
        guard requestGate.completeLoad(request) else { return }
        let endsPaused = pendingLoad?.endsPaused == true
        pendingLoad = nil
        activeStreamedStart = loadedStreamedStart
        acceptedMusicInput = nil
        beginRunReset()
        musicMomentDetector.markNextFrameAsBaseline()
        progressReducer.dismiss()
        loadingProgress = nil
        hasPublishedFirstFrame = true
        pendingRunRequest = loadRunStartRequest
        loadRunStartRequest = nil
        isPaused = endsPaused
        setAppScreen(endsPaused ? .paused : .playing)
        refreshSaveSlots()
        onRunRequestSettled?(.loadCompleted)
        refreshMusic()
    }

    /// The worker could not load the run: stay on the current screen with the
    /// error shown. The worker stays paused, so an earlier run is not advanced.
    /// Damaged content marks the slot as corrupted if the slot's file is still
    /// the one the load opened (compared by identity, the file is not read).
    @MainActor
    private func handleLoadFailed(request: UInt64, slot: Int, message: String, kind: RunLoadFailureKind) {
        guard requestGate.failLoad(request, message: message) else { return }
        let loaded = pendingLoad
        pendingLoad = nil
        if kind == .damagedContent, let loaded, loaded.request == request, loaded.slot == slot {
            corruptedSlotMarks.markFailedLoad(
                slot: slot, loadedContent: loaded.identity.markKey,
                currentContent: loaded.store.slotFileIdentity(slot: slot)?.markKey
            )
        }
        loadRunStartRequest = nil
        refreshSaveSlots()
        onRunRequestSettled?(.loadFailed)
        refreshMusic()
    }

    /// The worker saved the run. A matching Save & Quit returns to the title.
    @MainActor
    private func handleSaveCompleted(request: UInt64, slot: Int) {
        corruptedSlotMarks.clear(slot: slot)
        let quit = requestGate.completeSave(request)
        refreshSaveSlots()
        if quit { returnToTitle() }
        onRunRequestSettled?(.saveCompleted)
    }

    /// The worker could not save (or refused): report it and stay on the
    /// current screen, even for a Save & Quit. A failed Save & Quit also
    /// closes the save picker and dialog, back to the pause menu with the
    /// error.
    @MainActor
    private func handleSaveFailed(request: UInt64, message: String) {
        let failedSaveQuit = requestGate.pendingSaveQuit == request
        requestGate.failSave(request, message: message)
        if failedSaveQuit && slotPicker == .save {
            slotPicker = nil
            slotConfirmation = nil
        }
        onRunRequestSettled?(.saveFailed)
    }

    /// The worker deleted the dead run's saves: re-read the slots. A slot it
    /// could not delete shows `failureMessage` on the status line.
    @MainActor
    private func handleRunSavesDeleted(failureMessage: String?) {
        refreshSaveSlots()
        if let failureMessage {
            requestGate.setError(failureMessage)
        }
    }

    /// Deletes slot `slot` (1...3) and refreshes the slot list.
    func deleteSlot(slot: Int) throws {
        try SaveStore.effectiveShared.delete(slot: slot)
        corruptedSlotMarks.clear(slot: slot)
        refreshSaveSlots()
    }

    func resetClock() {
        resetInput()
        simulationWorker.enqueueCommand(.resetClock, targetTick: 0)
        resetTelemetry()
    }

    /// The app or its window stopped being the active one. Resets like
    /// `resetClock()`, then shows the pause menu if a run is on screen. A
    /// pending slot load ends on the pause menu instead of the playing screen.
    /// Coming back does not resume.
    func resignActive() {
        resetClock()
        // The worker keeps held input, and a press no tick has consumed, until
        // the next write, which comes only after it may tick again on Resume.
        simulationWorker.clearInput()
        pendingLoad?.endsPaused = true
        guard appScreen == .playing else { return }
        pause()
    }

    /// Drops all held and pending input, for a new run or a world change.
    private func resetInput() {
        inputAdapter.reset()
        lastInputSnapshot = .empty
    }

    /// Releases held paint and cast but keeps pending movement in the shim;
    /// any other adapter drops all its input.
    private func releaseHeldInput() {
        if let shimInputAdapter {
            shimInputAdapter.heldInput.reset()
        } else {
            inputAdapter.reset()
        }
        lastInputSnapshot = .empty
    }

    /// Copies the model's aim and brush selections into the shim right before
    /// its tick, so the snapshot carries them (a shim reset clears them).
    private func pushSelectionsToShim() {
        guard let shimInputAdapter else { return }
        shimInputAdapter.castAim = castAim
        shimInputAdapter.selectedMaterial = selectedMaterial
        shimInputAdapter.explosionBrushSelected = explosionBrushSelected
        shimInputAdapter.heldInput.setBrushRadius(brushRadius)
    }

    func setKeyboard(_ controls: GameplayControls) {
        shimInputAdapter?.gameplayInput.setKeyboard(controls)
    }

    func setTouch(_ control: GameplayControl, pressed: Bool) {
        shimInputAdapter?.gameplayInput.setTouch(control, pressed: pressed)
    }

    func activateControl(_ control: GameplayControl) {
        shimInputAdapter?.gameplayInput.activate(control)
    }

    func setPaintHeld(_ held: Bool, cell: CellPosition?) {
        guard !appScreen.isSandbox else { return }
        shimInputAdapter?.heldInput.setPaintHeld(held, cell: cell)
    }

    func setBrushRadius(_ radius: Int) {
        guard !appScreen.isSandbox else { return }
        let clamped = max(1, min(BrushShape.maxRadius, radius))
        brushRadius = clamped
        // `update(at:)` copies it into the shim before each tick.
    }

    /// One press of a size control: up for a positive `direction`, down for a
    /// negative one, along `BrushRadius.steps`.
    func stepBrushRadius(_ direction: Int) {
        setBrushRadius(BrushRadius.stepped(from: brushRadius, direction: direction))
    }

    // MARK: - Flask / fluid

    func collectFluid() {
        guard !appScreen.isSandbox, let cell = flaskAimCell, errorMessage == nil else { return }
        simulationWorker.enqueueCommand(.fluidAction(.collect(at: cell)), targetTick: nextTargetTick)
    }

    func pourFluid() {
        guard !appScreen.isSandbox, let cell = flaskAimCell, errorMessage == nil else { return }
        simulationWorker.enqueueCommand(.fluidAction(.pour(at: cell)), targetTick: nextTargetTick)
    }

    func throwFlask() {
        guard !appScreen.isSandbox, let cell = flaskAimCell, errorMessage == nil else { return }
        simulationWorker.enqueueCommand(.fluidAction(.throwFlask(at: cell)), targetTick: nextTargetTick)
    }

    func updatePaintHeldCell(_ cell: CellPosition?) {
        guard !appScreen.isSandbox else { return }
        shimInputAdapter?.heldInput.updatePaintCell(cell)
    }

    func setCastHeld(_ held: Bool) {
        guard !appScreen.isSandbox else { return }
        shimInputAdapter?.heldInput.setCastHeld(held)
    }

    func setViewport(_ viewport: FixtureViewport) {
        viewportColumns = viewport.columns
        viewportRows = viewport.rows
        simulationWorker.writeViewport(viewport)
    }

    func paint(_ position: CellPosition) {
        guard !appScreen.isSandbox, errorMessage == nil else { return }
        simulationWorker.enqueueCommand(.paint(at: position, material: selectedMaterial), targetTick: nextTargetTick)
    }

    /// One click or drag segment of the pointer. With the explosion brush this
    /// does nothing: the held input alone fires blasts.
    func paintStroke(from start: CellPosition, to end: CellPosition) {
        guard !appScreen.isSandbox, errorMessage == nil,
              case let .stroke(from, to, radius, material)? = BrushAction.perCell(
                  from: start, to: end, radius: brushRadius, material: selectedMaterial,
                  explosionSelected: explosionBrushSelected) else { return }
        simulationWorker.enqueueCommand(.paintStroke(from: from, to: to, radius: radius, material: material),
                                        targetTick: nextTargetTick)
    }

    #if os(macOS)
    /// Headless `dig-to-exit` only: asks the worker to clear under the character
    /// every tick until it latches the exit band (`SimulationCommand.clearExitShaft`).
    /// The worker clears from where the character is on each tick, so the character
    /// falls through the band and latches completion in mid-air, however far the
    /// worker runs ahead of this frame. The request is for this frame's run: a run
    /// started before the worker reads it drops it.
    /// - Returns: false when no cave run is being played above the band, or while
    ///   the boss seals the exit (`bossSealsExit`).
    func digToExit() -> Bool {
        guard appScreen == .playing, errorMessage == nil, let bundle = currentBundle,
              bundle.outcome == .playing, !bossSealsExit,
              case .notInSanctuary = bundle.sanctuaryState, !bundle.isLevelComplete,
              bundle.runWorldKind == .cave, let bounds = bundle.worldBounds else { return false }
        let bandTop = bounds.y.lowerBound + bundle.worldSize.height / CaveRun.completionBandFraction
        guard bundle.character.position.y > bandTop else { return false }
        simulationWorker.enqueueCommand(.clearExitShaft(runGeneration: bundle.runGeneration), targetTick: 0)
        return true
    }

    /// Whether a run is being played whose undefeated boss seals the exit.
    var bossSealsExit: Bool {
        guard appScreen == .playing, let boss = currentBundle?.boss else { return false }
        return boss.status != .defeated
    }

    /// Headless `boss-arena` only: starts a run on the boss level with the
    /// character in the arena, in place of any run being played.
    /// - Returns: false on a sandbox screen or while another run start is pending.
    func startHeadlessBossArena(seed: UInt64) -> Bool {
        guard !appScreen.isSandbox, requestGate.beginRunStart() else { return false }
        beginRunReset()
        activeStreamedStart = nil
        setAppScreen(.playing)
        beginRunLoading(.startBossArena(seed: seed))
        refreshMusic()
        return true
    }

    /// Headless `grant-gold` only: adds gold to the run in the sanctuary.
    /// - Returns: false when no cave run is being played in a sanctuary.
    func grantHeadlessGold(_ amount: Int) -> Bool {
        guard appScreen == .playing, errorMessage == nil, let bundle = currentBundle,
              bundle.runWorldKind == .cave, case .inSanctuary = bundle.sanctuaryState else { return false }
        simulationWorker.enqueueCommand(.grantGold(amount), targetTick: 0)
        return true
    }

    /// Headless `grant-wand-parts` only: carries wand parts in the sanctuary.
    /// - Returns: false when no cave run is being played in a sanctuary.
    func grantHeadlessWandParts() -> Bool {
        guard appScreen == .playing, errorMessage == nil, let bundle = currentBundle,
              bundle.runWorldKind == .cave, case .inSanctuary = bundle.sanctuaryState else { return false }
        simulationWorker.enqueueCommand(.grantWandParts, targetTick: 0)
        return true
    }
    #endif

    func setCastAim(_ position: CellPosition?) {
        guard !appScreen.isSandbox else { return }
        castAim = position
        simulationWorker.enqueueCommand(.castAim(position), targetTick: nextTargetTick)
    }

    func startCasting() {
        guard !appScreen.isSandbox else { return }
        shimInputAdapter?.heldInput.setCastHeld(true)
    }

    func stopCasting() {
        shimInputAdapter?.heldInput.setCastHeld(false)
    }

    func cycleWandMaterial(_ direction: Int) {
        let current = WandMaterials.normalized(selectedMaterial)
        let candidates = WandMaterials.all.filter { materialDiscovery.selectable.contains($0) }
        guard !candidates.isEmpty else { return }
        let index = candidates.firstIndex(of: current) ?? 0
        selectedMaterial = candidates[(index + (direction >= 0 ? 1 : -1) + candidates.count) % candidates.count]
        // Also tell worker about the change (though worker doesn't use material for simulation)
    }

    func cycleWandSlot(_ direction: Int) {
        guard !appScreen.isSandbox else { return }
        simulationWorker.enqueueCommand(.cycleWandSlot(direction), targetTick: nextTargetTick)
    }

    @discardableResult
    func toggleCraftingGrid() -> Bool {
        guard !appScreen.isSandbox, isCraftingAllowed else { return false }
        showCraftingGrid.toggle()
        simulationWorker.enqueueCommand(.toggleGrid, targetTick: nextTargetTick)
        return true
    }

    func hideCraftingGrid() {
        showCraftingGrid = false
    }

    /// Sends the grid's spell to the worker, which puts it in the wand. The
    /// ingredients leave the grid only when it reports the delivery.
    func tryCraft() {
        // Not during a wand edit: committing it would overwrite the delivered spell.
        guard pendingCraft == nil, !wandEditMode, isCraftingAllowed else { return }
        var gridAfter = craftingGrid
        guard let (_, blueprint) = gridAfter.tryCraft(registry: .standard) else { return }
        craftRequestCount += 1
        pendingCraft = (craftRequestCount, gridAfter)
        // Due at once: a run start resets the tick count a later target would wait for.
        simulationWorker.enqueueCommand(
            .tryCraft(spell: Spell(blueprint: blueprint), request: craftRequestCount), targetTick: 0)
    }

    private func craftSettled(request: UInt64, delivered: Bool) {
        guard let pending = pendingCraft, pending.request == request else { return }
        pendingCraft = nil
        if delivered {
            craftingGrid = pending.gridAfter
        }
    }

    /// Tap on crafting slot `index`: an occupied slot is cleared, an empty one
    /// takes one unit of the selected brush material. The grid is UI state on
    /// the main thread (the worker treats grid commands as no-ops).
    func placeInCraftingGrid(index: Int) {
        guard pendingCraft == nil, let slot = craftingGrid.slot(at: index) else { return }
        if !slot.isEmpty {
            clearCraftingGridSlot(index: index)
            return
        }
        guard selectedMaterial != .empty else { return }
        _ = craftingGrid.setSlot(index, material: selectedMaterial, count: 1)
        simulationWorker.enqueueCommand(.placeInGrid(index: index, material: selectedMaterial), targetTick: nextTargetTick)
    }

    func clearCraftingGridSlot(index: Int) {
        guard pendingCraft == nil, craftingGrid.slot(at: index) != nil else { return }
        craftingGrid.clearSlot(index)
        simulationWorker.enqueueCommand(.clearGridSlot(index: index), targetTick: nextTargetTick)
    }

    // MARK: - Wand edit

    /// Enter wand edit mode: capture current wand slots into the edit buffer.
    func enterWandEdit() {
        // Not while a craft is unanswered: the buffer would miss its spell.
        guard pendingCraft == nil, wandAssembly == nil, isSanctuaryWandEditAllowed else { return }
        wandEditMode = true
        wandEditBuffer = activeWand.slots
        wandEditSourceSlot = nil
    }

    /// Picks wand edit slot `index`: with no move source picked it becomes the
    /// source; otherwise the source spell moves to `index` (picking the source
    /// again clears the pick). A drag is a pick on press plus a pick on release.
    func pickWandEditSlot(_ index: Int) {
        guard wandEditMode, index >= 0, index < wandEditBuffer.count else { return }
        guard let source = wandEditSourceSlot else {
            wandEditSourceSlot = index
            return
        }
        wandEditSourceSlot = nil
        if source != index {
            moveWandSpell(from: source, to: index)
        }
    }

    /// Move spell from wand slot `from` to slot `to` in the edit buffer.
    func moveWandSpell(from: Int, to: Int) {
        guard wandEditMode else { return }
        guard from >= 0 && from < wandEditBuffer.count,
              to >= 0 && to < wandEditBuffer.count else { return }
        let spell = wandEditBuffer[from]
        wandEditBuffer.remove(at: from)
        wandEditBuffer.insert(spell, at: to)
    }

    /// Remove spell from wand slot `index` in the edit buffer.
    func removeWandSpell(at index: Int) {
        guard wandEditMode else { return }
        guard index >= 0 && index < wandEditBuffer.count else { return }
        wandEditBuffer[index] = nil
        wandEditSourceSlot = nil
    }

    /// Commit wand edit buffer to the authoritative wand via simulation command.
    func commitWandEdit() {
        guard wandEditMode else { return }
        // Send commit command with buffer; worker applies and bundle syncs activeWand next tick.
        simulationWorker.enqueueCommand(.commitWandEdit(buffer: wandEditBuffer), targetTick: nextTargetTick)
        wandEditMode = false
        wandEditBuffer = []
        wandEditSourceSlot = nil
    }

    /// Discard uncommitted wand edits.
    func discardWandEdit() {
        guard wandEditMode else { return }
        // Revert local state immediately
        wandEditMode = false
        wandEditBuffer = []
        wandEditSourceSlot = nil
        // Worker re-aligns its controller with the run's wand; the payload is ignored.
        simulationWorker.enqueueCommand(.discardWandEdit(preEditWand: activeWand), targetTick: nextTargetTick)
    }

    /// Per-frame work on `.sandbox`: waits for the scenario's first bundle and
    /// then dismisses the loading screen. Writes no input and publishes no
    /// snapshot, discovery, session best, world map or death screen.
    private func updateSandboxFrame() {
        audioEngine.listenerPosition = nil
        if let pending = pendingRunRequest {
            guard simulationWorker.runStartsApplied() >= pending else { return }
            pendingRunRequest = nil
        }
        guard let bundle = currentBundle, bundle.sandbox != nil, bundle.renderFrame != nil else { return }
        if !hasPublishedFirstFrame {
            hasPublishedFirstFrame = true
            progressReducer.dismiss()
            loadingProgress = nil
        }
    }

    private static let inputLog = Logger(subsystem: "Noirpx", category: "input")

    /// The request's case name alone, for the log: its seed, modifiers and
    /// offer id stay out of it.
    private static func logName(of request: RunControlRequest) -> String {
        switch request {
        case .restart: "restart"
        case .newRun: "newRun"
        case .nextLevel: "nextLevel"
        case .exitSanctuary: "exitSanctuary"
        case .purchaseSanctuaryOffer: "purchaseSanctuaryOffer"
        }
    }

    /// Runs an adapter's run-control request through the matching run action.
    /// Called after tick; a dropped request is not re-delivered. A request is
    /// dropped while a load or a run start is in flight.
    private func dispatchRunControl(_ request: RunControlRequest) {
        let runStartInFlight = pendingRunRequest.map { simulationWorker.runStartsApplied() < $0 } ?? false
        guard !requestGate.isLoadPending, !runStartInFlight else {
            Self.inputLog.notice("dropped run control \(Self.logName(of: request), privacy: .public): a load or run start is in flight")
            return
        }
        switch request {
        case .restart(let newSeed):
            restart(newSeed: newSeed)
        case .newRun(let seed, let modifiers):
            newRun(seed: seed, modifiers: modifiers)
        case .nextLevel:
            // Bypasses the `levelCompleteRequestGeneration` latch; a duplicate
            // is harmless because the worker applies a next level only once
            // the level is complete.
            nextLevel()
        case .exitSanctuary:
            exitSanctuary()
        case .purchaseSanctuaryOffer(let offerId):
            purchaseSanctuaryOffer(offerId)
        }
    }

    func update(at time: Double) {
        // Covers every return below, the sandbox frame and the death screen.
        defer { refreshMusic() }
        let frameStartUs = nowUs()
        let now = ProcessInfo.processInfo.systemUptime
        if wallStart > 0 {
            let frameUs = UInt64((now - wallStart) * 1_000_000)
            frameRing.append(frameUs)
        }
        wallStart = now
        absorbWorkerTiming()

        // Only advance the simulation when a run is active. Menu screens keep
        // the worker paused and do not consume tick input. Scenario playback
        // consumes no input and publishes no run state.
        switch appScreen {
        case .playing:
            break
        case .sandbox:
            updateSandboxFrame()
            let frameWorkUs = nowUs() - frameStartUs
            frameWorkRing.append(frameWorkUs)
            return
        case .title, .paused, .settings, .died, .sandboxList:
            let frameWorkUs = nowUs() - frameStartUs
            frameWorkRing.append(frameWorkUs)
            return
        }

        // `pause()` moves to `.paused`, which returned above, so this branch is
        // only a guard for the paused flag on the playing screen: it writes no
        // input and releases the shim's held paint and cast. The release on a
        // real pause happens once, in `pause()`.
        if isPaused {
            shimInputAdapter?.heldInput.reset()
            lastInputSnapshot = .empty
            let frameWorkUs = nowUs() - frameStartUs
            frameWorkRing.append(frameWorkUs)
            return
        }

        // One adapter tick per frame. Its press edges (a quick tap released
        // before this frame) reach the worker exactly once. The run control
        // is dispatched before the write, so a run start's input reset, or the
        // held-input release of a dispatched next level or sanctuary exit,
        // makes this frame write `.empty`.
        pushSelectionsToShim()
        var input = inputAdapter.tick(previous: lastInputSnapshot)
        let runControl = input.runControl
        input.runControl = nil
        lastInputSnapshot = input
        if let runControl {
            dispatchRunControl(runControl)
        }
        simulationWorker.writeInput(lastInputSnapshot)

        // While a run start is pending, the front buffer may still hold the
        // previous run's frame. Check the applied counter BEFORE reading the
        // bundle: the worker bumps it after writing the new run's baseline.
        if let pending = pendingRunRequest {
            guard simulationWorker.runStartsApplied() >= pending else {
                audioEngine.listenerPosition = nil
                let frameWorkUs = nowUs() - frameStartUs
                frameWorkRing.append(frameWorkUs)
                return
            }
            pendingRunRequest = nil
        }

        // Read front buffer and publish state
        let bundle = currentBundle!
        // NSLog("[GameModel.update] seed=%llu renderFrame=%@ tick=%llu", bundle.seed, bundle.renderFrame == nil ? "nil" : "set", bundle.tick)
        // Ignore the initial .empty bundle (seed == 0, renderFrame == nil) so
        // model.snapshot / model.renderFrame stay nil until a valid run bundle
        // is published. This prevents MetalSurface from drawing a black frame.
        // A scenario bundle left over from the sandbox is treated the same way:
        // no publish, discovery, session best, world map or death screen.
        if bundle.seed == 0 || bundle.renderFrame == nil || bundle.sandbox != nil {
            audioEngine.listenerPosition = nil
            let frameWorkUs = nowUs() - frameStartUs
            frameWorkRing.append(frameWorkUs)
            return
        }

        acceptRunFrame(MusicBundleInput(bundle))

        // Feed listener position (character body center) to audio engine,
        // which smooths it per tick; a new run re-seeds the filter.
        if listenerRunGeneration != bundle.runGeneration {
            listenerRunGeneration = bundle.runGeneration
            audioEngine.listenerPosition = nil
        }
        audioEngine.updateListener(target: bundle.character.cameraCenter, tick: bundle.tick)

        // Track run start for sim/wall ratio: initialize on first bundle,
        // reset when seed changes (newRun) or tick resets backward (restart).
        if runWallStart == 0 {
            runWallStart = now
            observedStartTick = bundle.tick
            currentSeed = bundle.seed
        } else if bundle.seed != currentSeed || bundle.tick < observedStartTick {
            runWallStart = now
            observedStartTick = bundle.tick
            currentSeed = bundle.seed
            // Run restarted or new run — clear world map.
            worldMap = nil
            showWorldMap = false
        }

        // Cave world map: initialize on first bundle, update each tick. A
        // streamed run keeps `streamedMapTracker` instead (below): a cell-level
        // `WorldMap` of its 16,384 x 32,768 world would take ~36 MiB.
        if let bounds = bundle.worldBounds, bundle.residentChunks == nil {
            if worldMap == nil {
                worldMap = WorldMap(worldMinX: bounds.x.lowerBound,
                                    worldMinY: bounds.y.lowerBound,
                                    worldWidth: bounds.x.upperBound - bounds.x.lowerBound + 1,
                                    worldHeight: bounds.y.upperBound - bounds.y.lowerBound + 1,
                                    blockSize: 4)
            }
            if let columns = viewportColumns, let rows = viewportRows {
                let biomeConfig = CaveBiomeRoster.config(forLevel: bundle.level, height: bundle.worldSize.height)
                // Derive the visible cell range from the live camera center each tick
                // (columns/rows only change on resize) so map reveal follows the player.
                let center = bundle.character.cameraCenter
                let visibleCells = FixtureViewport.visibleCellRange(center: center,
                                                                    columns: columns,
                                                                    rows: rows)
                worldMap?.update(snapshot: bundle.snapshot,
                                 visibleCells: visibleCells,
                                 biomeConfig: biomeConfig,
                                 spawn: bundle.worldSpawn)
            }
        }

        // Streamed map: one per run generation, revealed from the camera view
        // clamped to the world as the renderer clamps it. Scenario frames
        // returned above; a Cave Run frame drops any streamed map.
        if bundle.residentChunks != nil {
            var visibleCells: FixtureViewport.CellRange?
            if let columns = viewportColumns, let rows = viewportRows, let bounds = bundle.worldBounds {
                visibleCells = StreamedWorldMap.visibleCells(center: bundle.character.cameraCenter,
                                                             columns: columns, rows: rows, worldBounds: bounds)
            }
            streamedMapTracker.update(runGeneration: bundle.runGeneration, spawn: bundle.worldSpawn,
                                      visibleCells: visibleCells)
        } else {
            streamedMapTracker.reset()
        }

        // Update published state from bundle
        renderFrame = bundle.renderFrame
        snapshot = bundle.snapshot
        // Leaving the sanctuary or dying closes the crafting panel.
        if showCraftingGrid && !isCraftingAllowed {
            showCraftingGrid = false
        }
        // So does leaving the sanctuary or its run for the wand assembly panel.
        if let open = wandAssembly, !isCurrent(open, in: bundle) {
            wandAssembly = nil
        }
        activeWand = bundle.activeWand
        secondaryWand = bundle.secondaryWand
        manaPool = ManaPool(
            maximum: UInt8(bundle.maxMana),
            regenerationPerTick: UInt8(activeWand.manaRegenPerTick),
            startingMana: UInt8(bundle.mana)
        )
        flaskContents = bundle.flask.contents
        flaskCapacity = bundle.flask.capacity

        // Update material discovery from snapshot
        scanAndDiscover(bundle: bundle)

        if dailyRunProgress != nil {
            dailyRunProgress!.deepestDepth = max(
                dailyRunProgress!.deepestDepth,
                bundle.worldSpawnY - bundle.character.position.y
            )
        }

        let bestDepthBefore = sessionBestDepth
        // Handle run outcome transitions
        if bundle.outcome == .died {
            finishDailyRun()
        }
        if bundle.outcome != .playing {
            if bundle.outcome == .died, capturedDeathRunGeneration != bundle.runGeneration {
                capturedDeathRunGeneration = bundle.runGeneration
                sessionBestLevel = max(sessionBestLevel, bundle.level)
                // Depth from world spawn
                let depth = bundle.worldSpawnY - bundle.character.position.y
                sessionBestDepth = max(sessionBestDepth, depth)
            }
            // Transition to death screen on first non-playing bundle
            if appScreen == .playing {
                setAppScreen(.died)
            }
        }

        let momentFrame = MusicMomentFrame(
            bundle, showsDeathScreen: appScreen == .died,
            bestDepthBefore: bestDepthBefore, bestDepthAfter: sessionBestDepth)
        if let moment = musicMomentDetector.observe(momentFrame) {
            audioEngine.playStinger(moment.rawValue)
        }

        // The run stands still after the exit-band latch until the next level
        // is requested. The generation stops a repeat while the worker has not
        // yet applied the request; a failed build keeps the generation, so the
        // failure is reported once and never retried.
        if bundle.isLevelComplete, bundle.outcome == .playing,
           case .notInSanctuary = bundle.sanctuaryState,
           levelCompleteRequestGeneration != bundle.runGeneration {
            levelCompleteRequestGeneration = bundle.runGeneration
            nextLevel()
        }

        // Throttled summary recompute (~1 Hz at 60 Hz)
        updatesSinceSummary += 1
        if updatesSinceSummary >= 30 {
            updatesSinceSummary = 0
            recomputeTelemetrySummary()
        }

        let frameWorkUs = nowUs() - frameStartUs
        frameWorkRing.append(frameWorkUs)
    }

    /// Takes one run frame that passed `update(at:)`'s filters: dismisses the
    /// loading screen and chooses its music.
    private func acceptRunFrame(_ input: MusicBundleInput) {
        // Dismiss loading screen on the first valid frame (renderFrame != nil
        // and seed != 0). Sticky latch: never re-show on subsequent frames or R/N.
        if !hasPublishedFirstFrame {
            hasPublishedFirstFrame = true
            progressReducer.dismiss()
            loadingProgress = nil
        }
        acceptedMusicInput = input
        refreshMusic()
    }

    /// Test seam: stands in for a run frame `update(at:)` accepted.
    func acceptRunFrameForTesting(_ input: MusicBundleInput) {
        acceptRunFrame(input)
    }

    /// Sends the director's cue and ambience bed to the audio engine when they
    /// change. Called after a whole state change, never between its steps.
    private func refreshMusic() {
        let cue = musicDirector.cue(screen: appScreen, isLoading: loadingProgress != nil,
                                    input: acceptedMusicInput)
        if musicDirector.bedSlug != lastSentBedSlug {
            lastSentBedSlug = musicDirector.bedSlug
            audioEngine.setAmbienceBed(lastSentBedSlug)
        }
        guard cue != lastSentMusicCue else { return }
        lastSentMusicCue = cue
        audioEngine.setMusicCue(cue)
    }

    private var wallStart = 0.0
    private var runWallStart = 0.0   // wall time when current run started (seconds)

    /// Scan `chunks` for materials not yet discovered, observing any found.
    /// A streamed run (residency mask set) holds up to 324 chunks, so only
    /// the chunks of the 427-cell view centered on the camera focus are
    /// scanned.
    private func scanAndDiscover(bundle: SnapshotBundle) {
        guard !materialDiscovery.discovered.isSuperset(of: drawableMaterials) else { return }
        let undiscovered = drawableMaterials.subtracting(materialDiscovery.discovered)
        let scanRegion: ChunkRegion? = bundle.residentChunks == nil ? nil : StreamedRunCamera.visibleChunks(
            focus: StreamedRun.focus(forCameraCenter: bundle.character.cameraCenter)
        )
        var found = Set<SimulationCore.Material>()
        for chunk in bundle.snapshot.fullChunks where scanRegion?.contains(chunk.position) ?? true {
            for material in chunk.cells where material != .empty {
                found.insert(material)
            }
            if undiscovered.isSubset(of: found) {
                break
            }
        }
        if !found.isEmpty {
            materialDiscovery.observe(Array(found))
        }
    }

    // MARK: - AppScreen state machine

    /// Sets the app screen and tells the simulation worker to pause/resume
    /// accordingly. The worker only ticks when the screen is `.playing` or
    /// `.sandbox`.
    private func setAppScreen(_ screen: AppScreen) {
        // A screen change makes a pending Save & Quit success stale.
        requestGate.cancelSaveQuit()
        appScreen = screen
        simulationWorker.setSimulationPaused(!screen.advancesSimulation)
    }

    /// Opens the settings screen. Simulation stays paused.
    /// Records the current screen so `closeSettings()` can return to it.
    func openSettings() {
        settingsOrigin = appScreen
        setAppScreen(.settings)
        refreshMusic()
    }

    /// Closes the settings screen and returns to the screen that opened it.
    /// Falls back to `.title` if origin is unknown.
    func closeSettings() {
        if let origin = settingsOrigin {
            setAppScreen(origin)
        } else {
            setAppScreen(.title)
        }
        settingsOrigin = nil
        refreshMusic()
    }

    /// Pauses the simulation. Input stops flowing to the worker; the worker
    /// stops advancing ticks but still drains run-control commands.
    func pause() {
        guard !appScreen.isSandbox else { return }
        isPaused = true
        releaseHeldInput()
        setAppScreen(.paused)
        refreshMusic()
    }

    /// Resumes the simulation from a paused state.
    func resume() {
        guard !appScreen.isSandbox else { return }
        isPaused = false
        slotPicker = nil
        slotConfirmation = nil
        setAppScreen(.playing)
        refreshMusic()
    }

    /// Toggles the pause state. The sandbox screens have no pause.
    func togglePause() {
        guard !appScreen.isSandbox else { return }
        if isPaused {
            resume()
        } else {
            pause()
        }
    }

    /// Handles an action tag hit in the HUD component tree (`GameUI.standard`).
    /// Exhaustive: every tag is dispatched or explicitly ignored. On the
    /// sandbox screens only the sandbox controls have any effect.
    func handleActionTag(_ tag: DisplayActionTag) {
        if appScreen.isSandbox && !Self.isSandboxControl(tag) { return }
        switch tag {
        case .pauseResume:
            togglePause()
        case .pauseRestart:
            restart()
        case .pauseNewRun:
            newRun()
        case .pauseSettings:
            openSettings()
        case .titleSettings:
            openSettings()
        case .titleQuit:
            quitApp()
        case .titleContinue, .slotPickerSelect, .slotPickerClose, .pauseSaveQuit,
             .slotOverwriteConfirm, .slotOverwriteCancel,
             .slotDeleteRequest, .slotDeleteConfirm, .slotDeleteCancel:
            // A Save & Quit write on the worker may be in flight, so the slot
            // files are only re-read when none is pending.
            if slotConfirmation == nil, requestGate.pendingSaveQuit == nil {
                switch tag {
                case .slotPickerSelect where slotPicker == .save,
                     .slotDeleteRequest where slotPicker != nil:
                    refreshSaveSlots()
                default:
                    break
                }
            }
            applySlotPicker(slotPickerAction(for: tag))
        case .deathToTitle:
            returnToTitle()
        case .titleNewRun:
            slotPicker = nil
            guard !requestGate.isLoadPending else { return }
            activeStreamedStart = nil
            seedEntryOpen = true
            setAppScreen(.title)
            refreshMusic()
        case .titleDailyRun:
            slotPicker = nil
            dailyRun()
        case .titleStreamedRun:
            slotPicker = nil
            guard !requestGate.isLoadPending else { return }
            activeStreamedStart = settingsStore.streamedRunStart ?? .spawnPad
            newRun(seed: UInt64.random(in: 1...UInt64.max))
        case .pauseQuitMenu:
            returnToTitle()
        case .settingsTab(let tab):
            settingsTab = tab
        case .adjustMasterVolume(_, _, _, _, _, let progress):
            masterVolume = max(0, min(1, Float(progress) / 100.0))
        case .adjustSfxVolume(_, _, _, _, _, let progress):
            sfxVolume = max(0, min(1, Float(progress) / 100.0))
        case .adjustMusicVolume(_, _, _, _, _, let progress):
            musicVolume = max(0, min(1, Float(progress) / 100.0))
        case .settingsToggleMute:
            isMuted.toggle()
        case .setTextScale(let v):
            settingsStore.setTextScale(v)
        case .setReducedMotion(let b):
            settingsStore.setReducedMotion(b)
        case .setHighContrast(let b):
            settingsStore.setHighContrast(b)
        case .setColorblindMode(let m):
            settingsStore.setColorblindMode(m)
        case .settingsClose, .settingsScrim:
            closeSettings()
        case .titleSeedEntry:
            slotPicker = nil
            guard !requestGate.isLoadPending else { return }
            seedEntryOpen = true
        case .titleSeedDigit(let i):
            if seedEntryValue.count < 20 {
                seedEntryValue.append("\(i)")
            }
        case .titleSeedBackspace:
            if !seedEntryValue.isEmpty {
                seedEntryValue.removeLast()
            }
        case .titleSeedClear:
            seedEntryValue = ""
        case .titleSeedRandom:
            seedEntryValue = String(UInt64.random(in: UInt64.min ... UInt64.max))
        case .titleSeedStart:
            if let seed = UInt64(seedEntryValue) {
                startTitleRun(seed: seed)
                seedEntryOpen = false
                seedEntryValue = ""
            }
        case .titleModifierToggle(let modifier):
            pendingRunModifiers.formSymmetricDifference(modifier)

        // Sandbox
        case .titleSandbox:
            openSandboxList()
        case .sandboxScenario(let index):
            startSandbox(index: index)
        case .sandboxPage(let page):
            if appScreen == .sandboxList { sandboxListPage = max(0, page) }
        case .sandboxBack, .sandboxToTitle:
            leaveSandbox()
        case .sandboxRestart:
            restartSandbox()

        // In-game HUD (GameUI.standard in-game components)
        case .toggleWorldMap:
            toggleWorldMap()
        case .toggleWorldMapView:
            toggleWorldMapView()
        case .toggleInventory:
            toggleInventory()
        case .toggleMaterialPicker:
            toggleMaterialPicker()
        case .toggleDebugPanel:
            toggleDebugPanel()
        case .hudPanel:
            break  // a panel background swallows the click; nothing to do
        case .cycleMaterial:
            cycleWandMaterial(1)
        case .pauseGame:
            if appScreen == .playing { pause() }
        case .touchControl(let control):
            // A one-shot activation (accessibility, pointer click). Touches hold
            // the control through `setTouch` from the iOS input view instead.
            activateControl(control)
        case .restart:
            restart()
        case .newRun:
            newRun()

        // Crafting panel
        case .toggleCrafting:
            toggleCraftingGrid()
        case .closeCrafting:
            hideCraftingGrid()
        case .craft:
            tryCraft()
        case .craftingSlot(let index):
            placeInCraftingGrid(index: index)
        case .clearCraftingSlot(let index):
            clearCraftingGridSlot(index: index)

        // Wand edit panel
        case .wandSlot(let index), .wandDropTarget(let index):
            pickWandEditSlot(index)
        case .removeWandSpell(let index):
            removeWandSpell(at: index)
        case .commitWandEdit:
            commitWandEdit()
        case .discardWandEdit:
            discardWandEdit()
        case .enterWandEdit:
            enterWandEdit()

        // Sanctuary
        case .buySanctuaryOffer(let index):
            if case .inSanctuary(let visit) = sanctuaryState,
               visit.shopInventory.offers.indices.contains(index) {
                purchaseSanctuaryOffer(visit.shopInventory.offers[index].id)
            }
        case .takeSanctuaryPerk(let perk):
            if case .inSanctuary(let visit) = sanctuaryState,
               visit.perkChoice.isOpen, visit.perkChoice.offers.contains(perk) {
                takeSanctuaryPerk(perk)
            }
        case .rerollSanctuaryShop:
            if case .inSanctuary(let visit) = sanctuaryState,
               SanctuaryPanelComponent.rerollAvailable(visit, gold: runGold) {
                rerollSanctuaryShop()
            }
        case .exitSanctuary:
            exitSanctuary()

        // Wand assembly panel
        case .openWandAssembly:
            openWandAssembly()
        case .cycleWandAssemblyPart(let type):
            cycleWandAssemblyPart(type)
        case .confirmWandAssembly:
            confirmWandAssembly()
        case .cancelWandAssembly:
            cancelWandAssembly()

        // Brush selection
        case .selectMaterial(let material):
            if materialDiscovery.selectable.contains(material) { selectedMaterial = material }
        case .selectErase:
            selectedMaterial = .empty
        case .selectExplosion:
            explosionBrushSelected = true
        }
    }

    /// Testable quit handler. When set, `quitApp()` calls this instead of
    /// directly terminating the app. Used by tests to verify quit flow.
    /// Internal (package-private) so only tests within the package can inject.
    var quitHandler: (() -> Void)? = nil

    /// Quits the application (macOS only; delegates to NSApp termination).
    /// In tests, injects `quitHandler` to verify invocation without actually quitting.
    func quitApp() {
#if os(macOS)
        if let handler = quitHandler {
            handler()
        } else {
            NSApplication.shared.terminate(nil)
        }
#else
        // iOS: no direct quit API; leave running.
        // In tests, quitHandler can still be invoked if injected.
        if let handler = quitHandler {
            handler()
        }
#endif
    }

    /// Stores the seed chosen on the title screen for use when a run starts.
    func setTitleSeed(_ seed: UInt64) {
        titleSeed = seed
    }

    /// Starts a cave run with the given seed, switching to `.playing`.
    func startTitleRun(seed: UInt64) {
        guard !appScreen.isSandbox, !requestGate.isLoadPending else { return }
        titleSeed = seed
        setAppScreen(.playing)
        newRun(seed: seed, modifiers: pendingRunModifiers)
        pendingRunModifiers = .none
        refreshMusic()
    }

    /// Returns to the title screen, pausing the simulation.
    func returnToTitle() {
        finishDailyRun()
        activeStreamedStart = nil
        streamedMapTracker.reset()
        acceptedMusicInput = nil
        musicMomentDetector.reset()
        if loadingProgress != nil || pendingRunRequest != nil { endRunLoading() }
        isPaused = false
        slotPicker = nil
        slotConfirmation = nil
        setAppScreen(.title)
        refreshSaveSlots()
        refreshMusic()
    }

    /// Asks `SlotPickerFlow` what `tag` does given the current picker,
    /// dialog, slot statuses and pending requests.
    private func slotPickerAction(for tag: DisplayActionTag) -> SlotPickerAction {
        SlotPickerFlow.action(
            for: tag,
            picker: slotPicker,
            confirmation: slotConfirmation,
            statuses: saveSlotStatuses,
            loadPending: requestGate.isLoadPending,
            savePending: requestGate.pendingSaveQuit != nil,
            saveAllowed: SlotPickerFlow.saveAllowed(runModifiers: currentBundle?.runModifiers ?? .none)
        )
    }

    /// Applies a slot picker decision from `SlotPickerFlow`.
    private func applySlotPicker(_ action: SlotPickerAction) {
        switch action {
        case .open(.save):
            guard appScreen == .paused && isPaused else { return }
            requestGate.clearStatusError()
            refreshSaveSlots()
            slotConfirmation = nil
            slotPicker = .save
        case .open(.load):
            guard appScreen == .title else { return }
            refreshSaveSlots()
            closeSeedEntry()
            slotPicker = .load
        case .save(let slot):
            slotConfirmation = nil
            saveRun(slot: slot, quitOnSuccess: true)
        case .confirm(let confirmation):
            slotConfirmation = confirmation
        case .cancelConfirmation:
            slotConfirmation = nil
        case .load(let slot):
            do {
                try loadRun(slot: slot)
            } catch {
                requestGate.setError(RunPersistenceMessages.message(operation: .load, slot: slot, error: error))
                refreshSaveSlots()
            }
        case .delete(let slot):
            slotConfirmation = nil
            deleteCorruptedSlot(slot: slot)
        case .close:
            slotPicker = nil
            slotConfirmation = nil
        case .ignore:
            break
        }
    }

    /// Deletes `slot` only if it still holds its marked file or is corrupted
    /// on disk, then re-reads the statuses. A failed removal shows the error on
    /// the status line; a slot that is no longer corrupted is left alone
    /// without a message.
    private func deleteCorruptedSlot(slot: Int) {
        do {
            if corruptedSlotMarks.matches(slot: slot, currentContent: slotMarkKey(slot)) {
                try SaveStore.effectiveShared.delete(slot: slot)
                corruptedSlotMarks.clear(slot: slot)
            } else {
                corruptedSlotMarks.clear(slot: slot)
                _ = try SaveStore.effectiveShared.deleteCorrupted(slot: slot)
            }
        } catch {
            requestGate.setError(RunPersistenceMessages.message(operation: .delete, slot: slot, error: error))
        }
        refreshSaveSlots()
    }

    /// Closes the seed entry overlay without changing screens.
    func closeSeedEntry() {
        seedEntryOpen = false
        seedEntryValue = ""
    }

    /// Dismisses the seed entry overlay and returns to the title screen.
    func dismissSeedEntry() {
        closeSeedEntry()
        returnToTitle()
    }

    /// Handles Escape key press: leaves the sandbox list or playback for the
    /// title screen; closes Settings back to the screen that opened it (a
    /// paused run stays paused); steps back out of the slot picker (dialog,
    /// then picker; ignored while a Save & Quit is pending), else dismisses
    /// seed entry if open, else closes the wand assembly panel while it is on
    /// screen, otherwise toggles pause when in gameplay (playing or paused).
    func handleEscape() {
        if appScreen.isSandbox { leaveSandbox(); return }
        if appScreen == .settings { closeSettings(); return }
        if slotPicker != nil || slotConfirmation != nil {
            applySlotPicker(slotPickerAction(for: .slotPickerClose))
        } else if seedEntryOpen {
            dismissSeedEntry()
        } else if shownWandAssembly != nil {
            wandAssembly = nil
        } else if appScreen == .playing || appScreen == .paused {
            togglePause()
        }
    }

    // MARK: - Daily run

    /// Starts a daily challenge run with today's UTC date seed.
    /// The seed is deterministic per UTC day; everyone playing on the same
    /// day shares the same seed. Daily best depth/score is stored in the settings storage.
    func dailyRun() {
        guard !appScreen.isSandbox, !requestGate.isLoadPending else { return }
        let date = dailyDateProvider()
        let dailySeed = SimulationCore.DailySeed.seed(for: date)
        titleSeed = dailySeed
        activeStreamedStart = nil
        setAppScreen(.playing)
        newRun(seed: dailySeed, modifiers: .none)
        // `newRun` refuses only for a sandbox screen or a pending load, both
        // guarded above, so the run started here and its reset has already
        // finished the previous daily run: mark the new one afterwards.
        dailyRunProgress = DailyRunProgress(dateHash: Self.dateHash(for: date), deepestDepth: 0)
        pendingRunModifiers = .none
        refreshMusic()
    }

    /// The date hash (`year*10000 + month*100 + day`) for the current UTC day.
    static func dateHash(for date: Date = Date()) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = components.year,
              let month = components.month,
              let day = components.day else { return 0 }
        return year * 10000 + month * 100 + day
    }

    /// Settings-storage key for the daily best depth of a given date hash.
    private static func dailyBestKey(dateHash: Int) -> String {
        "noirpx.dailyBest.\(dateHash)"
    }

    /// Records the marked daily run's deepest depth under its start day, then unmarks it.
    private func finishDailyRun() {
        guard let progress = dailyRunProgress else { return }
        dailyRunProgress = nil
        recordDailyBest(depth: progress.deepestDepth, dateHash: progress.dateHash)
    }

    /// Stores the player's best depth for the day `dateHash` in the settings storage,
    /// keeping only the highest value for the day. One entry per day.
    func recordDailyBest(depth: Int, dateHash: Int) {
        guard depth > 0 else { return }
        let key = Self.dailyBestKey(dateHash: dateHash)
        let previous = settingsStorage.integer(forKey: key)
        if depth > previous {
            settingsStorage.set(depth, forKey: key)
        }
    }

    /// Reads the stored daily best depth for the given date hash.
    func dailyBestDepth(dateHash: Int) -> Int {
        settingsStorage.integer(forKey: Self.dailyBestKey(dateHash: dateHash))
    }
}

/// Ring buffer implementation
private struct RingBuffer<Element> {
    private var storage: [Element]
    private var head = 0
    private var count = 0
    let capacity: Int

    init(capacity: Int, defaultValue: Element) {
        precondition(capacity > 0)
        self.capacity = capacity
        self.storage = Array(repeating: defaultValue, count: capacity)
    }

    mutating func append(_ element: Element) {
        storage[head] = element
        head = (head + 1) % capacity
        if count < capacity { count += 1 }
    }

    var elements: [Element] {
        guard count == capacity else { return Array(storage[0..<count]) }
        return Array(storage[head..<capacity] + storage[0..<head])
    }

    var isEmpty: Bool { count == 0 }
    var currentCount: Int { count }
}

extension SnapshotBundle {
    /// The kind of world a run is being played in.
    var runWorldKind: DisplayWorldKind { residentChunks == nil ? .cave : .streamed }
}
