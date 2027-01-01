import Foundation
import GamePersistence
import GamePresentation
import SimulationCore

/// Every HUD and menu screen as a named picture (`HUDRender --catalog`), so
/// merge reports can compare screens between commits. All inputs are fixed:
/// a pixel changes only when the code that draws or fills a screen changes.
enum UICatalog {
    struct Entry {
        enum Content {
            /// A frame of the standard HUD tree.
            case hud(DisplayListState)
            case loading(LoadingScreenInput)
        }

        /// Kebab-case; the PNG file name.
        let name: String
        let content: Content
        /// The canvas the picture is drawn on; the windowed game's when nil.
        var canvas: HUDCanvas?
    }

    /// Never the app's version, so a version bump changes no picture.
    static let versionString = "0.0.0"

    /// The windowed game's default content size in points and backing scale
    /// (`HeadlessOptions` in AppleHost).
    private static let windowWidth = 1343
    private static let windowHeight = 767
    private static let backingScale = 2

    /// The app's HUD canvas at its default window size, drawn at one pixel per
    /// canvas pixel, and 44 points in pixels of that canvas.
    static func canvas() throws -> (canvas: HUDCanvas, minimumTouchTarget: Int) {
        guard let window = HUDCanvas(destinationWidth: windowWidth * backingScale,
                                     destinationHeight: windowHeight * backingScale),
              let canvas = HUDCanvas(destinationWidth: window.width, destinationHeight: window.height),
              canvas.pixelScale == 1 else {
            throw CatalogError("no 1:1 HUD canvas for a \(windowWidth)x\(windowHeight) window")
        }
        let touchTarget = (Double(44 * backingScale) / Double(window.pixelScale)).rounded(.up)
        return (canvas, Int(touchTarget))
    }

    static func entries() throws -> [Entry] {
        let (canvas, minimumTouchTarget) = try canvas()
        let slots = saveSlots(withPreview: true)
        // An iPhone in landscape (852x393 points, 1:1), the screen where the shop
        // lists the perks in place of its offers.
        guard let phoneCanvas = HUDCanvas(destinationWidth: 852, destinationHeight: 393) else {
            throw CatalogError("no HUD canvas for an 852x393 phone")
        }
        // An iPhone SE (667x375 points, 1:1) both ways up, where the shop's
        // header row has no room for Reroll.
        guard let seLandscapeCanvas = HUDCanvas(destinationWidth: 667, destinationHeight: 375),
              let sePortraitCanvas = HUDCanvas(destinationWidth: 375, destinationHeight: 667) else {
            throw CatalogError("no HUD canvas for a 667x375 phone")
        }

        // The run every screen starts from, generated once per call.
        let startingRun = try CaveRun(seed: HUDRender.RunScene().seed, width: 256, height: 128)

        /// A screen without a run (title, seed entry, title settings).
        func menu(_ name: String, _ configure: (inout MenuScene) -> Void) -> Entry {
            var scene = MenuScene()
            configure(&scene)
            return Entry(name: name, content: .hud(menuState(scene, canvas: canvas)))
        }
        /// A screen over a run, on `screenCanvas` when given.
        func run(_ name: String, canvas screenCanvas: HUDCanvas? = nil,
                 _ configure: (inout HUDRender.RunScene) throws -> Void) throws -> Entry {
            var scene = HUDRender.RunScene()
            scene.version = versionString
            scene.versionString = versionString
            scene.showRunDetails = true
            scene.minimumTouchTarget = minimumTouchTarget
            scene.saveSlotStatuses = slots
            try configure(&scene)
            let state: DisplayListState
            if scene.seed == startingRun.seed && scene.tick == 0 {
                var run = startingRun
                for effect in scene.playerStatuses { run.applyPlayerStatus(effect) }
                state = try HUDRender.buildState(from: run, scene: scene, canvas: screenCanvas ?? canvas)
            } else {
                state = try HUDRender.buildState(scene, canvas: screenCanvas ?? canvas)
            }
            return Entry(name: name, content: .hud(state), canvas: screenCanvas)
        }
        func spell(_ id: String) throws -> Spell {
            guard let blueprint = RecipeRegistry.blueprintById[id] else {
                throw CatalogError("no spell \(id) in the recipe registry")
            }
            return Spell(blueprint: blueprint)
        }
        let perkOffers = SanctuaryPerkChoice.generate(seed: 42, level: 1, activePerks: []).offers
        /// The sanctuary of the `sanctuary-panel` picture: the full shop of seed
        /// 42 level 1 (spells, wands, flask fills and perks) at the
        /// second-lowest price, so affordable and dimmed rows both show. With
        /// `bought`, the first offer of each kind is gone and its perk active.
        /// With `rerolled`, the offers are the index-1 draw of the same counts
        /// and the visit's reroll is used.
        func sanctuaryScene(_ scene: inout HUDRender.RunScene, bought: Bool = false, rerolled: Bool = false) {
            let unlockedSpellIds = RecipeRegistry.standard.recipes.map { $0.id }
            var shop = SanctuaryShopGenerator.generate(
                seed: 42, level: 1, unlockedSpellIds: unlockedSpellIds,
                activePerks: [], freeChoicePerks: perkOffers)
            if rerolled {
                shop = SanctuaryShopGenerator.rerolled(
                    shop, seed: 42, level: 1, rerollIndex: 1, unlockedSpellIds: unlockedSpellIds,
                    activePerks: [], freeChoicePerks: perkOffers)
                scene.shopRerollIndex = 1
            }
            scene.inSanctuary = true
            scene.gold = shop.offers.map(\.price).sorted().dropFirst().first
            if bought {
                var kinds = Set<SanctuaryShopItem.Kind>()
                shop.offers = shop.offers.filter { offer in
                    guard kinds.insert(offer.kind).inserted else { return true }
                    if case .perk(let perk) = offer.item { scene.activePerks.insert(perk) }
                    return false
                }
            }
            scene.shop = shop
        }

        /// The fight with three quarters of the boss's health left.
        let bossBar = BossBarState(name: BossEncounter.displayName, health: 180, maxHealth: BossEncounter.maxHealth)
        /// A run with spell efficiency and quick hands whose selected spell costs
        /// 15 mp without them: the HUD shows 12.
        func perkEffectsScene(_ scene: inout HUDRender.RunScene) throws {
            scene.activePerks = [.spellEfficiency, .quickHands]
            scene.wand = Wand(slots: [try spell("blood_boil"), nil, nil, nil], activeSlotIndex: 0, capacity: 4)
        }
        /// The assembly panel over a sanctuary, ready to assemble from the
        /// headless part grant.
        func wandAssemblyScene(_ scene: inout HUDRender.RunScene) throws {
            scene.inSanctuary = true
            // The Now column lists the wand the scene's run starts with.
            let wand = try scene.seed == startingRun.seed
                ? startingRun.wands[0]
                : CaveRun(seed: scene.seed, width: 256, height: 128).wands[0]
            scene.wandAssembly = WandAssemblyDisplay(carried: CaveRun.headlessWandPartGrant, selection: [:],
                                                     currentWand: wand, baseSeed: scene.seed,
                                                     fasterManaRegen: false)
        }

        return [
            menu("title") { _ in },
            menu("title-continue") { $0.saveSlotStatuses = slots },
            menu("title-status-error") {
                $0.saveSlotStatuses = slots
                $0.statusError = RunPersistenceMessages.message(
                    operation: .load, slot: 3, error: SaveStoreError.corruptedSave)
            },
            menu("title-daily-best") { $0.saveSlotStatuses = slots; $0.dailyBestDepth = 1234 },
            menu("seed-entry") { $0.seedEntryOpen = true; $0.seedEntryValue = "12345" },
            menu("slot-picker-load") { $0.saveSlotStatuses = slots; $0.slotPicker = .load },
            menu("slot-picker-load-no-preview") {
                $0.saveSlotStatuses = saveSlots(withPreview: false)
                $0.slotPicker = .load
            },
            menu("slot-picker-load-streamed") {
                $0.saveSlotStatuses = saveSlotsWithStreamedRun()
                $0.slotPicker = .load
            },
            menu("slot-card-sanctuary") {
                $0.saveSlotStatuses = saveSlotsWithSanctuaryRun()
                $0.slotPicker = .load
            },
            try run("slot-picker-save") { $0.pauseOpen = true; $0.slotPicker = .save },
            try run("overwrite-dialog") {
                $0.pauseOpen = true
                $0.slotPicker = .save
                $0.slotConfirmation = SlotConfirmation(kind: .overwrite, slot: 1)
            },
            menu("delete-dialog") {
                $0.saveSlotStatuses = slots
                $0.slotPicker = .load
                $0.slotConfirmation = SlotConfirmation(kind: .delete, slot: 3)
            },
            menu("sandbox-list") {
                $0.titleScreen = false
                $0.sandboxList = SandboxListDisplay(titles: sandboxTitles)
            },
            // Playback draws only its panel; the world under it is not part of the HUD.
            Entry(name: "sandbox-playback", content: .hud(DisplayListState.sandboxPlayback(
                SandboxPlaybackDisplay(title: sandboxTitles[0], finished: true),
                version: versionString,
                viewportWidth: canvas.width,
                viewportHeight: canvas.height,
                minimumTouchTarget: minimumTouchTarget))),
        ] + SettingsTab.allCases.map { tab in
            menu("settings-\(tab.label.lowercased())") {
                $0.titleScreen = false
                $0.settingsOpen = true
                $0.settingsTab = tab
            }
        } + [
            try run("pause") { $0.pauseOpen = true },
            try run("pause-status-error") {
                $0.pauseOpen = true
                $0.statusError = RunPersistenceMessages.message(
                    operation: .save, slot: 1, error: RunSaveRefusal.hardcore)
            },
            // Two perks and a wand with a gap between its spells, so both lists show.
            try run("death-summary") {
                $0.died = true
                $0.activePerks = [.maxHealth, .fasterManaRegen]
                $0.wand = Wand(slots: [try spell("firebolt"), nil, try spell("ice_shard"), try spell("bomb")],
                               capacity: 4)
            },
            // No perks and no spells: the two lists read "none".
            try run("death-summary-empty") {
                $0.died = true
                $0.wand = Wand()
            },
            try run("playing-hud") { _ in },
            // Levitation master lifts the maximum to 270; 135 fills the bar to half.
            try run("hud-levitation-master") {
                $0.activePerks = [.levitationMaster]
                $0.levitationEnergy = 135
            },
            // Spell efficiency: the wand strip shows Blood Boil at 12 mp, not 15.
            // Quick hands changes no text while the inventory is closed.
            try run("hud-perk-effects") { try perkEffectsScene(&$0) },
            // Burning 3 s and wet 2 s share a line; stunned 1 s wraps to the next.
            try run("hud-player-statuses") {
                $0.playerStatuses = [
                    StatusEffect(status: .burning, remainingTicks: 180, source: .materialFire, potency: 5),
                    StatusEffect(status: .wet, remainingTicks: 120, source: .materialWater, potency: 0),
                    StatusEffect(status: .stunned, remainingTicks: 60, source: .explosion, potency: 0),
                ]
            },
            try run("brush-outline-small") { $0.brushOutline = true; $0.brushRadius = 6 },
            try run("brush-outline-large") {
                $0.brushOutline = true
                $0.brushRadius = 48
                $0.material = .empty
            },
            try run("inventory") { $0.openInventory = true },
            // The same run's inventory, which takes the wand strip's place.
            // Quick hands takes WAND 2's recharge from 20 to 15.
            try run("inventory-perk-effects") {
                try perkEffectsScene(&$0)
                $0.openInventory = true
            },
            try run("material-picker") { $0.openPicker = true },
            try run("material-picker-explosion") { $0.openPicker = true; $0.explosionBrush = true; $0.brushRadius = 32 },
            try run("debug-panel") { $0.openDebug = true; $0.framesPerSecond = 60; $0.renderedChunks = 12 },
            try run("world-map") { $0.includeMap = true },
            try run("wand-edit") { $0.wandEdit = true },
            // Quick hands: `RC:` shows the reduced recharge.
            try run("wand-edit-quick-hands") { $0.wandEdit = true; $0.activePerks = [.quickHands] },
            try run("sanctuary-panel") { sanctuaryScene(&$0) },
            // The shop after buying the first offer of each kind.
            try run("sanctuary-panel-bought") { sanctuaryScene(&$0, bought: true) },
            // The shop after its one reroll: new offers of the same kinds and
            // the Reroll button dim.
            try run("sanctuary-panel-reroll-used") {
                sanctuaryScene(&$0, rerolled: true)
            },
            // The free perk choice beside the shop: open, with the first
            // offer taken, and on an iPhone in landscape, where the shop lists
            // the perks in place of its offers.
            try run("sanctuary-perk-choice") {
                sanctuaryScene(&$0)
                $0.perkChoice = SanctuaryPerkChoice(offers: perkOffers, taken: nil)
            },
            try run("sanctuary-perk-taken") {
                sanctuaryScene(&$0)
                $0.perkChoice = SanctuaryPerkChoice(offers: perkOffers, taken: perkOffers.first)
            },
            try run("sanctuary-perk-choice-phone", canvas: phoneCanvas) {
                sanctuaryScene(&$0)
                $0.perkChoice = SanctuaryPerkChoice(offers: perkOffers, taken: nil)
                $0.touchControls = true
                $0.minimumTouchTarget = 44
                $0.safeAreaInsets = HUDInsets(left: 59, bottom: 21, right: 59)
            },
            // The same phone with the choice taken and gold for every offer: the
            // full shop in the columns the phone's height needs.
            try run("sanctuary-shop-phone", canvas: phoneCanvas) {
                sanctuaryScene(&$0)
                $0.gold = 10_000
                $0.perkChoice = SanctuaryPerkChoice(offers: perkOffers, taken: perkOffers.first)
                $0.touchControls = true
                $0.minimumTouchTarget = 44
                $0.safeAreaInsets = HUDInsets(left: 59, bottom: 21, right: 59)
            },
            // An iPhone SE in landscape with six offers: Reroll in the button rows.
            try run("sanctuary-shop-se-landscape", canvas: seLandscapeCanvas) {
                sanctuaryScene(&$0)
                let firstSix = Array($0.shop?.offers.prefix(6) ?? [])
                $0.shop?.offers = firstSix
                $0.gold = 10_000
                $0.perkChoice = SanctuaryPerkChoice(offers: perkOffers, taken: perkOffers.first)
                $0.touchControls = true
                $0.minimumTouchTarget = 44
            },
            // The same phone upright with the scene's 11 offers (a shop holds up
            // to 13), which take two columns.
            try run("sanctuary-shop-se-portrait", canvas: sePortraitCanvas) {
                sanctuaryScene(&$0)
                $0.gold = 10_000
                $0.perkChoice = SanctuaryPerkChoice(offers: perkOffers, taken: perkOffers.first)
                $0.touchControls = true
                $0.minimumTouchTarget = 44
            },
            try run("sanctuary-wand-assembly") { try wandAssemblyScene(&$0) },
            // Quick hands: Recharge reads the reduced value in Now and New.
            try run("sanctuary-wand-assembly-quick-hands") {
                try wandAssemblyScene(&$0)
                $0.activePerks = [.quickHands]
            },
            try run("exit-readout") { $0.showExitReadout = true },
            try run("boss-bar") { $0.bossBar = bossBar },
            try run("boss-bar-phone", canvas: phoneCanvas) {
                $0.bossBar = bossBar
                $0.touchControls = true
                $0.minimumTouchTarget = 44
                $0.safeAreaInsets = HUDInsets(left: 59, bottom: 21, right: 59)
            },
            // A host error with the debug panel closed, and one too long for
            // the phone's banner.
            try run("host-error") { $0.errorMessage = "Next level failed. Start a new run." },
            try run("host-error-phone", canvas: phoneCanvas) {
                $0.errorMessage = "Metal frame failed: the command buffer was not completed "
                    + "because the GPU reported that the device is out of memory"
                $0.touchControls = true
                $0.minimumTouchTarget = 44
                $0.safeAreaInsets = HUDInsets(left: 59, bottom: 21, right: 59)
            },
            // A streamed run 2,399 cells down with gold collected: the biome,
            // Depth and Gold lines and the death summary, both also on the
            // phone; then its map in the world and local views; then the HUD
            // inside the first sanctuary room.
            try run("streamed-hud") { $0.streamed = true; $0.gold = 137 },
            try run("streamed-hud-phone", canvas: phoneCanvas) {
                $0.streamed = true
                $0.gold = 137
                $0.touchControls = true
                $0.minimumTouchTarget = 44
                $0.safeAreaInsets = HUDInsets(left: 59, bottom: 21, right: 59)
            },
            try run("streamed-death-summary") { $0.streamed = true; $0.died = true },
            try run("streamed-death-summary-phone", canvas: phoneCanvas) {
                $0.streamed = true
                $0.died = true
                $0.touchControls = true
                $0.minimumTouchTarget = 44
                $0.safeAreaInsets = HUDInsets(left: 59, bottom: 21, right: 59)
            },
            try run("streamed-map") {
                $0.streamed = true
                $0.includeStreamedMap = true
                $0.streamedMapView = .world
            },
            try run("streamed-map-local") {
                $0.streamed = true
                $0.includeStreamedMap = true
                $0.streamedMapView = .local
            },
            try run("streamed-sanctuary-hud") { $0.streamed = true; $0.streamedSanctuary = true },
            // During play: in a sanctuary, or anywhere with the craftAnywhere perk.
            try run("crafting") { $0.craftingGrid = craftingGrid() },
            try run("touch-controls") { $0.touchControls = true },
            Entry(name: "loading", content: .loading(
                LoadingScreenInput(stage: .worldGen, current: 1, total: 4, message: "Carving caves…"))),
            Entry(name: "loading-error", content: .loading(
                LoadingScreenInput(stage: .error, message: "Initialization failed"))),
        ]
    }

    /// PNG bytes of one entry over opaque black.
    static func png(for entry: Entry) throws -> Data {
        let canvas = try entry.canvas ?? canvas().canvas
        var pixels: [UInt8]
        switch entry.content {
        case .hud(let state):
            pixels = HUDRender.blackFrame(width: canvas.width, height: canvas.height)
            HeadlessHUD.composite(state: state, canvas: canvas, onto: &pixels,
                                  width: canvas.width, height: canvas.height)
        case .loading(let input):
            pixels = LoadingScreen.pixels(width: canvas.width, height: canvas.height, input: input)
        }
        return PNGWriter.pngData(pixels, width: canvas.width, height: canvas.height)
    }

    /// Creates `directory` and writes `<name>.png` for every entry.
    static func write(to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for entry in try entries() {
            try png(for: entry).write(to: directory.appendingPathComponent("\(entry.name).png"))
        }
    }

    // MARK: - Fixed inputs

    private struct MenuScene {
        var titleScreen = true
        var seedEntryOpen = false
        var seedEntryValue = ""
        var saveSlotStatuses = SaveSlotStatus.allEmpty
        var slotPicker: SlotPickerMode?
        var slotConfirmation: SlotConfirmation?
        var settingsOpen = false
        var settingsTab = SettingsTab.audio
        var sandboxList: SandboxListDisplay?
        var statusError: String?
        var dailyBestDepth = 0
    }

    /// Fixed scenario titles, not the live catalog, so adding a scenario
    /// changes no picture.
    private static let sandboxTitles = ["Lava meets water", "Firebolt into an oil pool", "Sand pours on a ledge"]

    /// The state the app publishes on the title and settings screens.
    private static func menuState(_ scene: MenuScene, canvas: HUDCanvas) -> DisplayListState {
        DisplayListState(
            version: versionString,
            worldKind: .cave,
            seed: 42,
            worldWidth: 0,
            worldHeight: 0,
            tick: 0,
            dailyBestDepth: scene.dailyBestDepth,
            selectedMaterial: .sand,
            statusError: scene.statusError,
            sanctuaryState: .notInSanctuary,
            titleScreen: scene.titleScreen,
            versionString: versionString,
            saveSlotStatuses: scene.saveSlotStatuses,
            slotPicker: scene.slotPicker,
            slotConfirmation: scene.slotConfirmation,
            seedEntryOpen: scene.seedEntryOpen,
            seedEntryValue: scene.seedEntryValue,
            settingsOpen: scene.settingsOpen,
            settingsTab: scene.settingsTab,
            viewportWidth: canvas.width,
            viewportHeight: canvas.height,
            sandboxList: scene.sandboxList
        )
    }

    /// One occupied, one empty and one corrupted slot. Without a preview the
    /// occupied slot's sidecar has no health or wand fields.
    private static func saveSlots(withPreview: Bool) -> [SaveSlotStatus] {
        // The HUD prints save dates in the current time zone, so the date is
        // built from wall-clock components there: same text on every machine.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let saved = calendar.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: 12, minute: 30))
        let metadata = SaveSlotMetadata(
            slotIndex: 1, seed: 4242, level: 2, biomeName: "fungal", depthY: 87, runGold: 256,
            playTimeTicks: 18_000, saveDate: saved!, formatVersion: 1, fileSize: 4096,
            health: withPreview ? 73 : nil, maxHealth: withPreview ? 100 : nil,
            wandSummary: withPreview ? "Firebolt +2" : nil
        )
        return [.occupied(metadata), .empty, .corrupted]
    }

    /// `saveSlots(withPreview: true)` with a streamed run in slot 2: no
    /// level or preview fields, a depth in cells below the world's top. The
    /// card shows no gold.
    private static func saveSlotsWithStreamedRun() -> [SaveSlotStatus] {
        var slots = saveSlots(withPreview: true)
        guard case .occupied(let cave) = slots[0] else { preconditionFailure("slot 1 of the fixture is occupied") }
        slots[1] = .occupied(SaveSlotMetadata(
            slotIndex: 2, seed: 4242, level: 0, biomeName: StreamedWorldGenerator.bandNames[0], depthY: 2_087,
            runGold: 137, playTimeTicks: 18_000, saveDate: cave.saveDate, formatVersion: StreamedRunCodec.formatVersion,
            fileSize: 4096, runKind: .streamed
        ))
        return slots
    }

    /// `saveSlots(withPreview: true)` with a run saved in the sanctuary in slot 2:
    /// its second line names the level the run enters next.
    private static func saveSlotsWithSanctuaryRun() -> [SaveSlotStatus] {
        var slots = saveSlots(withPreview: true)
        guard case .occupied(let cave) = slots[0] else { preconditionFailure("slot 1 of the fixture is occupied") }
        var sanctuary = cave
        sanctuary.slotIndex = 2
        sanctuary.level = 2
        sanctuary.sanctuaryNextLevel = 3
        slots[1] = .occupied(sanctuary)
        return slots
    }

    private static func craftingGrid() -> CraftingGrid {
        var slots = Array(repeating: CraftingSlot(), count: 9)
        slots[0] = CraftingSlot(material: .sand, count: 3)
        slots[4] = CraftingSlot(material: .water, count: 1)
        return CraftingGrid(slots: slots)
    }

    struct CatalogError: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
