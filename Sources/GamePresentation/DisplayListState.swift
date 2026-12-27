import Foundation
import SimulationCore
import GamePersistence

/// World kind for HUD layout.
public enum DisplayWorldKind: Equatable, Sendable {
    case cave
    case beacon
    case streamed
}

/// Run outcome for HUD status line.
public enum DisplayOutcome: Equatable, Sendable {
    case playing
    case won
    case fell
    case exhausted
    case died
}

/// Warden state for beacon HUD.
public struct DisplayWarden: Equatable, Sendable {
    public let alive: Bool
    public let shield: Int
    public let burning: Bool
    public let lastHazardName: String?

    public init(alive: Bool, shield: Int, burning: Bool, lastHazardName: String?) {
        self.alive = alive
        self.shield = shield
        self.burning = burning
        self.lastHazardName = lastHazardName
    }
}

/// Which settings tab is currently open.
public enum SettingsTab: Equatable, Sendable, CaseIterable {
    case audio
    case graphics
    case controls
    case accessibility

    public var label: String {
        switch self {
        case .audio: return "Audio"
        case .graphics: return "Graphics"
        case .controls: return "Controls"
        case .accessibility: return "Accessibility"
        }
    }

    init?(label: String) {
        switch label.lowercased() {
        case "audio": self = .audio
        case "graphics": self = .graphics
        case "controls": self = .controls
        case "accessibility": self = .accessibility
        default: return nil
        }
    }
}

/// Complete input state for building a display list. Plain value type, no platform deps.
public struct DisplayListState: Equatable, Sendable {
    // Version / identity
    public let version: String
    public let worldKind: DisplayWorldKind
    public let seed: UInt64
    /// Run modifiers applied at creation (hardcore, noSanctuary, pacifist).
    public let runModifiers: RunModifiers
    public let worldWidth: Int
    public let worldHeight: Int

    // Character / run state
    public let position: CellPosition?
    public let tick: UInt64
    public let depth: Int?
    /// Cells left down to the cave's exit; nil where there is no exit to reach
    /// (sanctuary, streamed and sandbox runs, menus).
    public let cellsToExit: Int?
    /// True when the player has the burning status active.
    public let playerBurning: Bool
    /// True when the player has the poisoned status active.
    public let playerPoisoned: Bool
    /// True when the player has the frozen status active.
    public let playerFrozen: Bool
    /// True when the player has the stunned status active.
    public let playerStunned: Bool
    /// The player's active statuses with the ticks left; `HudBar` lists them
    /// under the bars. Empty outside a cave run.
    public let playerStatuses: StatusSlots
    public let outcome: DisplayOutcome?
    /// True once the run is over and the death summary is on screen.
    public var runEnded: Bool { outcome == .died }
    public let level: Int?
    public let biomeName: String?
    /// True while a streamed run's character is inside one of the world's
    /// sanctuary rooms. Not `sanctuaryState`, which unlocks wand editing.
    public let inStreamedSanctuary: Bool

    // Cave HUD
    public let health: Int?
    public let maxHealth: Int?
    public let energy: Int?
    public let maxEnergy: Int?
    public let runGold: Int
    public let flaskContents: [Material: Int]
    public let flaskCapacity: Int

    // Run summary
    public let kills: Int
    public let playTimeTicks: UInt64
    public let causeOfDeath: String?
    public let sessionBestLevel: Int
    public let sessionBestDepth: Int
    /// Today's daily-run best depth; set on the title screen, 0 when none.
    public let dailyBestDepth: Int
    /// Perks the run holds (SnapshotBundle.activePerks); the death summary lists them.
    public let activePerks: Set<PerkType>

    // Beacon HUD
    public let collectedBeacons: Int
    public let warden: DisplayWarden?

    // Brush / wand
    public let selectedMaterial: Material
    /// Paint brush radius in cells (1...`BrushShape.maxRadius`).
    public let brushRadius: Int
    /// The brush paints explosions instead of `selectedMaterial`.
    public let explosionBrushSelected: Bool
    /// Materials the player has discovered (`MaterialDiscovery.selectable`);
    /// the material picker offers Erase plus these.
    public let discoveredMaterials: Set<Material>
    /// The active wand as the simulation fires it; `activeSlotIndex` is the
    /// selected slot (`[` / `]`).
    public let wand: Wand
    /// Slot of `wand` that fires next in the cast sequence; nil when unknown.
    public let nextWandSlot: Int?
    /// The second held wand, if any.
    public let secondaryWand: Wand?
    public let manaPool: ManaPool

    // Crafting
    public let showCraftingGrid: Bool
    public let craftingAllowed: Bool
    public let craftingGrid: CraftingGrid

    // Status / diagnostics (debug panel)
    public let worldMap: WorldMap?
    /// A streamed run's explored map; nil outside streamed runs.
    public let streamedWorldMap: StreamedWorldMap?
    /// Presented frames per second, nil when not measured yet.
    public let framesPerSecond: Double?
    /// World chunks drawn in the last frame, nil when not measured yet.
    public let renderedChunks: Int?
    /// Host error (e.g. simulation initialization), drawn by
    /// `HostErrorBannerComponent`.
    public let errorMessage: String?
    /// One-line load/save failure shown on the title screen and the pause menu.
    public let statusError: String?

    // In-game panels: each opens and closes on its own trigger.
    public let worldMapOpen: Bool
    /// What a streamed run's map shows.
    public let streamedWorldMapView: StreamedWorldMapView
    public let inventoryOpen: Bool
    public let materialPickerOpen: Bool
    public let debugPanelOpen: Bool
    public let hoverLabel: String?
    /// The pointer on the world this frame; nil when the brush outline has
    /// nowhere to go (no run being played, pointer off the world).
    public let brushPointer: BrushPointer?
    /// The engaged boss, drawn by `BossBarComponent`; nil without one.
    public let bossBar: BossBarState?
    public let touchControls: Bool
    /// Smallest side of a touch target in canvas pixels: 44 points converted
    /// through the canvas magnification (`TouchControlsComponent` sizes its
    /// buttons to at least this).
    public let minimumTouchTarget: Int

    // Settings overlay
    public let settingsOpen: Bool
    public let settingsTab: SettingsTab
    public let masterVolume: Float
    public let sfxVolume: Float
    public let musicVolume: Float
    public let isMuted: Bool
    public let textScale: Float
    public let reducedMotion: Bool
    public let highContrast: Bool
    public let colorblindMode: String

    // Pause overlay
    public let pauseOpen: Bool

    // Title screen
    public let titleScreen: Bool
    public let versionString: String
    /// Status of each save slot (index 0 is slot 1); the title screen enables
    /// Continue from it and the slot picker draws one card per entry.
    public let saveSlotStatuses: [SaveSlotStatus]
    /// The open slot picker's mode, or nil when the picker is closed.
    public let slotPicker: SlotPickerMode?
    /// The question open over the slot picker, or nil when none is asked.
    public let slotConfirmation: SlotConfirmation?
    /// Continue is enabled unless every slot is empty (a corrupted slot still
    /// opens the list so the player can see it).
    public var continueEnabled: Bool {
        saveSlotStatuses.contains { $0 != .empty }
    }

    // Title seed entry
    public let seedEntryOpen: Bool
    public let seedEntryValue: String
    /// Pending run modifiers selected by the player on the seed-entry screen
    /// before starting a run. Reset to `.none` after the run begins.
    public let pendingRunModifiers: RunModifiers

    // Viewport dimensions for overlay rendering (independent of world size)
    public let viewportWidth: Int
    public let viewportHeight: Int
    /// Safe-area insets of the HUD canvas (canvas pixels). HUD elements that
    /// must stay visible (e.g. `HudBar`) lay out inside them.
    public let safeAreaInsets: HUDInsets

    // Sanctuary
    public let sanctuaryState: SanctuaryState?
    public var inSanctuary: Bool {
        if case .inSanctuary = sanctuaryState { return true }
        return false
    }
    /// Save & Quit is offered unless the run is hardcore.
    public var saveAllowed: Bool {
        SlotPickerFlow.saveAllowed(runModifiers: runModifiers)
    }

    // Wand edit (sanctuary only)
    public let wandEditMode: Bool
    public let wandEditBuffer: [Spell?]
    /// Slot picked as the move source in wand edit (tap a slot, then tap or
    /// release on the destination); nil when none is picked.
    public let wandEditSourceSlot: Int?
    /// Content of the wand assembly panel, drawn by
    /// `WandAssemblyPanelComponent`; nil when it is not open.
    public let wandAssembly: WandAssemblyDisplay?

    // Sandbox (see `SandboxScreens.swift`)
    /// The scenario list screen, drawn by `SandboxListComponent`; nil when it is not shown.
    public let sandboxList: SandboxListDisplay?
    /// Scenario playback controls, drawn by `SandboxPlaybackComponent`; nil
    /// outside playback. Build playback states with `DisplayListState.sandboxPlayback`.
    public let sandboxPlayback: SandboxPlaybackDisplay?

    public init(
        version: String,
        worldKind: DisplayWorldKind,
        seed: UInt64,
        runModifiers: RunModifiers = .none,
        worldWidth: Int,
        worldHeight: Int,
        position: CellPosition? = nil,
        tick: UInt64,
        depth: Int? = nil,
        cellsToExit: Int? = nil,
        level: Int? = nil,
        biomeName: String? = nil,
        inStreamedSanctuary: Bool = false,
        outcome: DisplayOutcome? = nil,
        health: Int? = nil,
        maxHealth: Int? = nil,
        energy: Int? = nil,
        maxEnergy: Int? = nil,
        runGold: Int = 0,
        flaskContents: [Material: Int] = [:],
        flaskCapacity: Int = 0,
        kills: Int = 0,
        playTimeTicks: UInt64 = 0,
        causeOfDeath: String? = nil,
        sessionBestLevel: Int = 1,
        sessionBestDepth: Int = 0,
        dailyBestDepth: Int = 0,
        activePerks: Set<PerkType> = [],
        collectedBeacons: Int = 0,
        warden: DisplayWarden? = nil,
        selectedMaterial: Material,
        brushRadius: Int = 1,
        explosionBrushSelected: Bool = false,
        discoveredMaterials: Set<Material> = [],
        wand: Wand = Wand(),
        nextWandSlot: Int? = nil,
        secondaryWand: Wand? = nil,
        manaPool: ManaPool = ManaPool(),
        showCraftingGrid: Bool = false,
        craftingAllowed: Bool = false,
        craftingGrid: CraftingGrid = CraftingGrid(),
        worldMap: WorldMap? = nil,
        streamedWorldMap: StreamedWorldMap? = nil,
        framesPerSecond: Double? = nil,
        renderedChunks: Int? = nil,
        errorMessage: String? = nil,
        statusError: String? = nil,
        worldMapOpen: Bool = false,
        streamedWorldMapView: StreamedWorldMapView = .local,
        inventoryOpen: Bool = false,
        materialPickerOpen: Bool = false,
        debugPanelOpen: Bool = false,
        hoverLabel: String? = nil,
        touchControls: Bool = false,
        minimumTouchTarget: Int = 44,
        sanctuaryState: SanctuaryState? = nil,
        wandEditMode: Bool = false,
        wandEditBuffer: [Spell?] = [],
        wandEditSourceSlot: Int? = nil,
        wandAssembly: WandAssemblyDisplay? = nil,
        pauseOpen: Bool = false,
        titleScreen: Bool = false,
        versionString: String = "",
        saveSlotStatuses: [SaveSlotStatus] = SaveSlotStatus.allEmpty,
        slotPicker: SlotPickerMode? = nil,
        slotConfirmation: SlotConfirmation? = nil,
        seedEntryOpen: Bool = false,
        seedEntryValue: String = "",
        pendingRunModifiers: RunModifiers = .none,
        settingsOpen: Bool = false,
        settingsTab: SettingsTab = .audio,
        masterVolume: Float = 1.0,
        sfxVolume: Float = 1.0,
        musicVolume: Float = 1.0,
        isMuted: Bool = false,
        textScale: Float = 1.0,
        reducedMotion: Bool = false,
        highContrast: Bool = false,
        colorblindMode: String = "none",
        viewportWidth: Int = 0,
        viewportHeight: Int = 0,
        safeAreaInsets: HUDInsets = .zero,
        sandboxList: SandboxListDisplay? = nil,
        sandboxPlayback: SandboxPlaybackDisplay? = nil,
        playerBurning: Bool = false,
        playerPoisoned: Bool = false,
        playerFrozen: Bool = false,
        playerStunned: Bool = false,
        playerStatuses: StatusSlots = StatusSlots(),
        brushPointer: BrushPointer? = nil,
        bossBar: BossBarState? = nil
    ) {
        self.version = version
        self.worldKind = worldKind
        self.seed = seed
        self.runModifiers = runModifiers
        self.worldWidth = worldWidth
        self.worldHeight = worldHeight
        self.position = position
        self.tick = tick
        self.depth = depth
        self.cellsToExit = cellsToExit
        self.playerBurning = playerBurning
        self.playerPoisoned = playerPoisoned
        self.playerFrozen = playerFrozen
        self.playerStunned = playerStunned
        self.playerStatuses = playerStatuses
        self.level = level
        self.biomeName = biomeName
        self.inStreamedSanctuary = inStreamedSanctuary
        self.outcome = outcome
        self.health = health
        self.maxHealth = maxHealth
        self.energy = energy
        self.maxEnergy = maxEnergy
        self.runGold = runGold
        self.flaskContents = flaskContents
        self.flaskCapacity = flaskCapacity
        self.kills = kills
        self.playTimeTicks = playTimeTicks
        self.causeOfDeath = causeOfDeath
        self.sessionBestLevel = sessionBestLevel
        self.sessionBestDepth = sessionBestDepth
        self.dailyBestDepth = dailyBestDepth
        self.activePerks = activePerks
        self.collectedBeacons = collectedBeacons
        self.warden = warden
        self.selectedMaterial = selectedMaterial
        self.brushRadius = brushRadius
        self.explosionBrushSelected = explosionBrushSelected
        self.discoveredMaterials = discoveredMaterials
        self.wand = wand
        self.nextWandSlot = nextWandSlot
        self.secondaryWand = secondaryWand
        self.manaPool = manaPool
        self.showCraftingGrid = showCraftingGrid
        self.craftingAllowed = craftingAllowed
        self.craftingGrid = craftingGrid
        self.worldMap = worldMap
        self.streamedWorldMap = streamedWorldMap
        self.framesPerSecond = framesPerSecond
        self.renderedChunks = renderedChunks
        self.errorMessage = errorMessage
        self.statusError = statusError
        self.worldMapOpen = worldMapOpen
        self.streamedWorldMapView = streamedWorldMapView
        self.inventoryOpen = inventoryOpen
        self.materialPickerOpen = materialPickerOpen
        self.debugPanelOpen = debugPanelOpen
        self.hoverLabel = hoverLabel
        self.touchControls = touchControls
        self.minimumTouchTarget = minimumTouchTarget
        self.sanctuaryState = sanctuaryState
        self.wandEditMode = wandEditMode
        self.wandEditBuffer = wandEditBuffer
        self.wandEditSourceSlot = wandEditSourceSlot
        self.wandAssembly = wandAssembly
        self.pauseOpen = pauseOpen
        self.settingsOpen = settingsOpen
        self.settingsTab = settingsTab
        self.masterVolume = masterVolume
        self.sfxVolume = sfxVolume
        self.musicVolume = musicVolume
        self.isMuted = isMuted
        self.textScale = textScale
        self.reducedMotion = reducedMotion
        self.highContrast = highContrast
        self.colorblindMode = colorblindMode
        self.titleScreen = titleScreen
        self.versionString = versionString
        self.saveSlotStatuses = saveSlotStatuses
        self.slotPicker = slotPicker
        self.slotConfirmation = slotConfirmation
        self.seedEntryOpen = seedEntryOpen
        self.seedEntryValue = seedEntryValue
        self.pendingRunModifiers = pendingRunModifiers
        self.viewportWidth = viewportWidth
        self.viewportHeight = viewportHeight
        self.safeAreaInsets = safeAreaInsets
        self.sandboxList = sandboxList
        self.sandboxPlayback = sandboxPlayback
        self.brushPointer = brushPointer
        self.bossBar = bossBar
    }

    /// A minimal empty state for use when no simulation state is available.
    public static let empty = DisplayListState(
        version: "",
        worldKind: .cave,
        seed: 0,
        worldWidth: 0,
        worldHeight: 0,
        tick: 0,
        selectedMaterial: .sand,
        playerBurning: false,
        playerPoisoned: false,
        playerFrozen: false,
        playerStunned: false
    )
}