import Foundation
import SimulationCore
import GamePersistence

/// World kind for HUD layout.
public enum DisplayWorldKind: Equatable, Sendable {
    case cave
    case beacon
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

/// Control scheme for help overlay.
public enum DisplayControlScheme: Equatable, Sendable {
    case keyboard
    case touch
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

/// Overlay visibility flags.
public struct DisplayOverlayVisibility: Equatable, Sendable {
    public let stats: Bool
    public let help: Bool
    public let crafting: Bool
    public let map: Bool

    public init(stats: Bool, help: Bool, crafting: Bool, map: Bool = false) {
        self.stats = stats
        self.help = help
        self.crafting = crafting
        self.map = map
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
    public let outcome: DisplayOutcome?
    public let level: Int?
    public let biomeName: String?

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

    // Beacon HUD
    public let collectedBeacons: Int
    public let warden: DisplayWarden?

    // Brush / wand
    public let selectedMaterial: Material
    public let brushRadius: Int
    public let isCasting: Bool
    public let discoveredMaterials: Set<Material>
    public let wand: Wand
    public let manaPool: ManaPool

    // Crafting
    public let showCraftingGrid: Bool
    public let craftingAllowed: Bool
    public let craftingGrid: CraftingGrid

    // Diagnostics
    public let framesPerSecond: Double?
    public let renderedChunks: Int?
    public let errorMessage: String?

    // Status
    public let hoveredMaterialName: String?
    public let hudVisible: Bool
    public let controls: DisplayControlScheme
    public let overlays: DisplayOverlayVisibility
    public let worldMap: WorldMap?

    // Metal HUD component tree state (slice s1)
    public let craftingOpen: Bool
    public let wandEditOpen: Bool
    public let worldMapOpen: Bool
    public let hoverLabel: String?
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
    public let continueEnabled: Bool
    public let versionString: String
    /// Save slot metadata for Continue button display (level, biome, depth, gold, playtime)
    public let saveSlots: [SaveSlotMetadata]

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
    public let sanctuaryShopInventory: SanctuaryShopInventory?
    public var inSanctuary: Bool {
        if case .inSanctuary = sanctuaryState { return true }
        return false
    }

    // Wand edit (sanctuary only)
    public let wandEditMode: Bool
    public let wandEditBuffer: [Spell?]
    /// Slot picked as the move source in wand edit (tap a slot, then tap or
    /// release on the destination); nil when none is picked.
    public let wandEditSourceSlot: Int?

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
        level: Int? = nil,
        biomeName: String? = nil,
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
        collectedBeacons: Int = 0,
        warden: DisplayWarden? = nil,
        selectedMaterial: Material,
        brushRadius: Int = 1,
        isCasting: Bool,
        discoveredMaterials: Set<Material> = [],
        wand: Wand = Wand(),
        manaPool: ManaPool = ManaPool(),
        showCraftingGrid: Bool = false,
        craftingAllowed: Bool = false,
        craftingGrid: CraftingGrid = CraftingGrid(),
        framesPerSecond: Double? = nil,
        renderedChunks: Int? = nil,
        errorMessage: String? = nil,
        hoveredMaterialName: String? = nil,
        hudVisible: Bool = true,
        controls: DisplayControlScheme = .keyboard,
        overlays: DisplayOverlayVisibility = DisplayOverlayVisibility(stats: false, help: false, crafting: false, map: false),
        worldMap: WorldMap? = nil,
        craftingOpen: Bool = false,
        wandEditOpen: Bool = false,
        worldMapOpen: Bool = false,
        hoverLabel: String? = nil,
        touchControls: Bool = false,
        minimumTouchTarget: Int = 44,
        sanctuaryState: SanctuaryState? = nil,
        sanctuaryShopInventory: SanctuaryShopInventory? = nil,
        wandEditMode: Bool = false,
        wandEditBuffer: [Spell?] = [],
        wandEditSourceSlot: Int? = nil,
        wandEditPending: Bool = false,
        pauseOpen: Bool = false,
        titleScreen: Bool = false,
        continueEnabled: Bool = false,
        versionString: String = "",
        saveSlots: [SaveSlotMetadata] = [],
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
        safeAreaInsets: HUDInsets = .zero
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
        self.level = level
        self.biomeName = biomeName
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
        self.collectedBeacons = collectedBeacons
        self.warden = warden
        self.selectedMaterial = selectedMaterial
        self.brushRadius = brushRadius
        self.isCasting = isCasting
        self.discoveredMaterials = discoveredMaterials
        self.wand = wand
        self.manaPool = manaPool
        self.showCraftingGrid = showCraftingGrid
        self.craftingAllowed = craftingAllowed
        self.craftingGrid = craftingGrid
        self.framesPerSecond = framesPerSecond
        self.renderedChunks = renderedChunks
        self.errorMessage = errorMessage
        self.hoveredMaterialName = hoveredMaterialName
        self.hudVisible = hudVisible
        self.controls = controls
        self.overlays = overlays
        self.worldMap = worldMap
        self.craftingOpen = craftingOpen
        self.wandEditOpen = wandEditOpen
        self.worldMapOpen = worldMapOpen
        self.hoverLabel = hoverLabel
        self.touchControls = touchControls
        self.minimumTouchTarget = minimumTouchTarget
        self.sanctuaryState = sanctuaryState
        self.sanctuaryShopInventory = sanctuaryShopInventory
        self.wandEditMode = wandEditMode
        self.wandEditBuffer = wandEditBuffer
        self.wandEditSourceSlot = wandEditSourceSlot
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
        self.continueEnabled = continueEnabled
        self.versionString = versionString
        self.saveSlots = saveSlots
        self.seedEntryOpen = seedEntryOpen
        self.seedEntryValue = seedEntryValue
        self.pendingRunModifiers = pendingRunModifiers
        self.viewportWidth = viewportWidth
        self.viewportHeight = viewportHeight
        self.safeAreaInsets = safeAreaInsets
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
        isCasting: false
    )
}