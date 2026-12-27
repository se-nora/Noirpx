import Foundation
import GamePersistence
import GamePresentation
import SimulationCore

/// Headless HUD renderer. Draws the app's HUD tree (`GameUI.standard`) for a
/// cave state over black and writes a PNG; `--json` lists the drawn items in
/// HUD canvas pixels (see the `canvas` provenance entry).
/// `--catalog <dir>` renders every screen of `UICatalog` instead.
/// Usage: HUDRender --ref <sha> --out <png> [--seed N] [--tick N] [--width W] [--height H] [--material M] [--json <path>] [--map] [--inventory] [--picker] [--debug]
struct HUDRender {
    /// What `buildState` varies; the defaults are the single-image mode's.
    internal struct RunScene {
        var seed: UInt64 = 42
        var tick: UInt64 = 0
        var material: Material = .sand
        var brushRadius = 1
        var explosionBrush = false
        /// The brush outline, with the pointer resting on the character.
        var brushOutline = false
        var includeMap = false
        var openInventory = false
        var openPicker = false
        var openDebug = false
        var version = HUDRender.version
        var versionString = ""
        /// Level, biome and levitation energy, as the app publishes them.
        var showRunDetails = false
        /// The ended run with a fixed summary.
        var died = false
        var framesPerSecond: Double?
        var renderedChunks: Int?
        /// Opens the crafting panel with this grid.
        var craftingGrid: CraftingGrid?
        /// Wand edit in a sanctuary.
        var wandEdit = false
        /// Playing in a sanctuary.
        var inSanctuary = false
        /// The wand assembly panel's content; the panel is closed when nil.
        var wandAssembly: WandAssemblyDisplay?
        var touchControls = false
        var minimumTouchTarget = 44
        /// The screen's safe area; the whole canvas by default.
        var safeAreaInsets = HUDInsets.zero
        var pauseOpen = false
        var saveSlotStatuses = SaveSlotStatus.allEmpty
        var slotPicker: SlotPickerMode?
        var slotConfirmation: SlotConfirmation?
        var errorMessage: String?
        var statusError: String?
        /// The sanctuary's offers; an empty shop when nil.
        var shop: SanctuaryShopInventory?
        /// The sanctuary's free perk choice; no perks offered by default.
        var perkChoice: SanctuaryPerkChoice = .empty
        /// The sanctuary's reroll index: 1 once the shop is rerolled.
        var shopRerollIndex = 0
        /// Gold carried; the run's own when nil.
        var gold: Int?
        /// The Exit line under the HUD bar.
        var showExitReadout = false
        /// The run sits deep in the streamed world (`streamedPosition`): a
        /// Depth line instead of the Exit line.
        var streamed = false
        /// Opens the streamed world map, explored from the spawn down to the
        /// character.
        var includeStreamedMap = false
        /// What the streamed map shows.
        var streamedMapView: StreamedWorldMapView = .local
        /// A streamed scene's character stands on the hall floor of the first
        /// sanctuary room instead of at `streamedPosition`.
        var streamedSanctuary = false
        /// Statuses the player carries, applied after the advance loop.
        var playerStatuses: [StatusEffect] = []
        /// Perks the run holds besides its own (a fresh run has none).
        var activePerks: Set<PerkType> = []
        /// Levitation energy on the bar; the run's own when nil.
        var levitationEnergy: Int?
        /// The active wand; the run's first wand when nil.
        var wand: Wand?
        /// The boss bar's content; no boss when nil.
        var bossBar: BossBarState?
    }

    /// A streamed scene's spawn pad and character cell.
    static let streamedSpawn = CellPosition(x: 8_192, y: -72)
    static let streamedPosition = CellPosition(x: 8_200, y: -2_400)

    static let version = "0.44.0"

    static func main() {
        let args = CommandLine.arguments.dropFirst()
        if args.contains("--catalog") {
            writeCatalog(arguments: Array(args))
            return
        }
        var ref: String?
        var outPath: String?
        var seed: UInt64 = 42
        var tick: UInt64 = 0
        var width = 480
        var height = 270
        var material: Material = .sand
        var jsonPath: String?
        var includeMap = false
        var openInventory = false
        var openPicker = false
        var openDebug = false

        var i = args.startIndex
        while i < args.endIndex {
            let arg = args[i]
            switch arg {
            case "--ref":
                i = args.index(after: i)
                guard i < args.endIndex else { usageError("Missing value for --ref") }
                ref = args[i]
            case "--out":
                i = args.index(after: i)
                guard i < args.endIndex else { usageError("Missing value for --out") }
                outPath = args[i]
            case "--seed":
                i = args.index(after: i)
                guard i < args.endIndex, let v = UInt64(args[i]) else { usageError("Invalid --seed") }
                seed = v
            case "--tick":
                i = args.index(after: i)
                guard i < args.endIndex, let v = UInt64(args[i]) else { usageError("Invalid --tick") }
                tick = v
            case "--width":
                i = args.index(after: i)
                guard i < args.endIndex, let v = Int(args[i]) else { usageError("Invalid --width") }
                width = v
            case "--height":
                i = args.index(after: i)
                guard i < args.endIndex, let v = Int(args[i]) else { usageError("Invalid --height") }
                height = v
            case "--material":
                i = args.index(after: i)
                guard i < args.endIndex, let raw = Int(args[i]), let m = Material(rawValue: UInt8(raw)) else { usageError("Invalid --material") }
                material = m
            case "--json":
                i = args.index(after: i)
                guard i < args.endIndex else { usageError("Missing value for --json") }
                jsonPath = args[i]
            case "--map":
                includeMap = true
            case "--inventory":
                openInventory = true
            case "--picker":
                openPicker = true
            case "--debug":
                openDebug = true
            case "-h", "--help":
                printUsage()
                return
            default:
                usageError("Unknown argument: \(arg)")
            }
            i = args.index(after: i)
        }

        guard let ref = ref else { usageError("--ref is required") }
        guard let outPath = outPath else { usageError("--out is required") }

        // The HUD canvas for the output size, as the app builds it for its drawable.
        guard let canvas = HUDCanvas(destinationWidth: width, destinationHeight: height) else {
            usageError("--width and --height must be positive")
        }

        // Build state from simulation
        var scene = RunScene()
        scene.seed = seed
        scene.tick = tick
        scene.material = material
        scene.includeMap = includeMap
        scene.openInventory = openInventory
        scene.openPicker = openPicker
        scene.openDebug = openDebug
        let state: DisplayListState
        do {
            state = try buildState(scene, canvas: canvas)
        } catch {
            fatalError("Failed to build state: \(error)")
        }

        // Draw the standard HUD tree over an opaque black frame, as the app does.
        var pixels = blackFrame(width: width, height: height)
        let list = HeadlessHUD.composite(state: state, canvas: canvas, onto: &pixels,
                                         width: width, height: height)

        // Write PNG
        do {
            try PNGWriter.write(pixels, width: width, height: height, to: outPath)
        } catch {
            fatalError("Failed to write PNG: \(error)")
        }

        // Write JSON provenance if requested
        if let jsonPath = jsonPath {
            let itemsJson = list.items.map { item -> [String: Any] in
                var dict: [String: Any] = ["kind": itemKind(item)]
                if let frame = item.frame {
                    dict["rect"] = ["x": frame.x, "y": frame.y, "width": frame.width, "height": frame.height]
                }
                if case .fillRect(_, let color) = item {
                    dict["color"] = ["r": color.r, "g": color.g, "b": color.b, "a": color.a]
                } else if case .strokeRect(_, let color, _) = item {
                    dict["color"] = ["r": color.r, "g": color.g, "b": color.b, "a": color.a]
                } else if case .roundRect(_, let color, _) = item {
                    dict["color"] = ["r": color.r, "g": color.g, "b": color.b, "a": color.a]
                } else if case .text(let rect, let runs, _) = item {
                    dict["rect"] = ["x": rect.x, "y": rect.y, "width": rect.width, "height": rect.height]
                    dict["text"] = runs.map { $0.text }.joined()
                    dict["bold"] = runs.first?.bold ?? false
                } else if case .swatch(_, let mat) = item {
                    let color = DisplayColor.material(mat)
                    dict["color"] = ["r": color.r, "g": color.g, "b": color.b, "a": color.a]
                }
                if let tag = item.actionTag {
                    dict["actionTag"] = tag.jsonString
                }
                return dict
            }

            let json: [String: Any] = [
                "provenance": [
                    "ref": ref,
                    "seed": seed,
                    "tick": tick,
                    "width": width,
                    "height": height,
                    "canvas": ["width": canvas.width, "height": canvas.height,
                               "pixelScale": canvas.pixelScale,
                               "x": canvas.placement.x, "y": canvas.placement.y],
                    "material": material.rawValue,
                    "worldKind": "cave"
                ],
                "items": itemsJson
            ]
            do {
                let data = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys, .prettyPrinted])
                try data.write(to: URL(fileURLWithPath: jsonPath))
            } catch {
                fatalError("Failed to write JSON: \(error)")
            }
        }
    }

    /// An opaque black RGBA frame.
    static func blackFrame(width: Int, height: Int) -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for i in stride(from: 3, to: pixels.count, by: 4) { pixels[i] = 255 }
        return pixels
    }

    private static func writeCatalog(arguments: [String]) {
        guard arguments.count == 2, arguments[0] == "--catalog", !arguments[1].hasPrefix("-") else {
            fputs("error: usage is HUDRender --catalog <dir>, with no other options\n", stderr)
            exit(1)
        }
        do {
            try UICatalog.write(to: URL(fileURLWithPath: arguments[1], isDirectory: true))
        } catch {
            fputs("error: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    private static func itemKind(_ item: DisplayItem) -> String {
        switch item {
        case .fillRect: return "fillRect"
        case .strokeRect: return "strokeRect"
        case .roundRect: return "roundRect"
        case .text: return "text"
        case .swatch: return "swatch"
        case .clip: return "clip"
        case .hitRegion: return "hitRegion"
        }
    }

    /// The state of a run screen: a fresh cave run for `scene`'s seed, advanced
    /// without input, with the panels and overlays `scene` asks for.
    internal static func buildState(_ scene: RunScene, canvas: HUDCanvas) throws -> DisplayListState {
        // Create CaveRun which sets up world + simulation + character
        var run = try CaveRun(seed: scene.seed, width: 256, height: 128)

        // Advance simulation for the requested number of ticks (no player input)
        for _ in 0..<scene.tick {
            try run.advance(horizontal: 0, jump: false)
        }
        for effect in scene.playerStatuses { run.applyPlayerStatus(effect) }

        // Delegate to the internal seam which contains all mapping logic
        return try buildState(from: run, scene: scene, canvas: canvas)
    }

    /// Builds a `DisplayListState` from a pre-configured `CaveRun`. This is a
    /// test seam that allows tests to inject a run with specific statuses and
    /// state, while still exercising the production mapping logic.
    /// The `scene` parameter configures display options (panels, overlays, etc.)
    /// but the run's simulation state is used as-is.
    internal static func buildState(from run: CaveRun, scene: RunScene, canvas: HUDCanvas) throws -> DisplayListState {
        // Map CaveRun.Outcome to DisplayOutcome
        let displayOutcome: DisplayOutcome?
        switch run.outcome {
        case .playing: displayOutcome = .playing
        case .died: displayOutcome = .died
        }

        // The scene's perks change the character's maximum levitation energy the
        // way selecting them in the run does.
        var perkedRun = run
        for perk in scene.activePerks.sorted(by: { $0.description < $1.description }) {
            _ = perkedRun.selectPerk(perk)
        }
        let maxEnergy = perkedRun.character.effectiveMaxLevitationEnergy

        // Build optional WorldMap for headless rendering
        var worldMap: WorldMap?
        if scene.includeMap {
            var map = WorldMap(worldMinX: 0, worldMinY: 0,
                               worldWidth: run.size.width, worldHeight: run.size.height,
                               blockSize: 4)
            let biomeConfig = CaveBiomeRoster.config(forLevel: 1, height: run.size.height)
            // Use initial viewport around spawn for the map reveal
            let spawn = run.world.spawn
            let viewportRange = FixtureViewport.CellRange(
                x: spawn.x - 256 ... spawn.x + 255,
                y: spawn.y - 128 ... spawn.y + 127
            )
            map.update(snapshot: run.simulation.snapshot,
                       visibleCells: viewportRange,
                       biomeConfig: biomeConfig,
                       spawn: run.world.spawn)
            worldMap = map
        }

        // A streamed scene keeps the cave run's HUD fields but stands at
        // `streamedPosition` in the streamed world, with what a streamed bundle
        // publishes there: the band name, an empty flask and no Exit line. Its
        // death has no kills, and its session best is this run's level 1 and
        // death depth.
        var streamedWorldMap: StreamedWorldMap?
        if scene.includeStreamedMap {
            // The app's camera (the long edge by the 291 rows it has on the
            // landscape catalog canvas) every 8 rows of the descent from the
            // spawn pad.
            var map = StreamedWorldMap(spawn: streamedSpawn)
            let descent = streamedSpawn.y - streamedPosition.y
            for y in stride(from: streamedSpawn.y, through: streamedPosition.y, by: -8) {
                let x = streamedSpawn.x + (streamedPosition.x - streamedSpawn.x) * (streamedSpawn.y - y) / descent
                if let cells = StreamedWorldMap.visibleCells(center: CellPosition(x: x, y: y),
                                                             columns: FixtureViewport.longEdgeCells, rows: 291,
                                                             worldBounds: StreamedWorldMap.worldCells) {
                    map.reveal(cells)
                }
            }
            streamedWorldMap = map
        }
        let streamedFlask = Flask()

        // Materials present in the generated world stand in for the player's
        // discovered set (the app's `MaterialDiscovery` scans the world the same way).
        var discovered = Set<Material>()
        for chunk in run.simulation.snapshot.fullChunks {
            for material in chunk.cells where material != .empty { discovered.insert(material) }
        }

        let sanctuary: SanctuaryState? = scene.wandEdit || scene.inSanctuary
            ? .inSanctuary(SanctuaryVisit(
                level: run.level,
                shopInventory: scene.shop ?? SanctuaryShopInventory(offers: [], generationSeed: scene.seed),
                enteredAtTick: scene.tick,
                perkChoice: scene.perkChoice,
                rerollIndex: scene.shopRerollIndex))
            : nil
        let died = scene.died

        let streamedWorld = scene.streamed ? StreamedWorldGenerator(seed: scene.seed) : nil
        let room = scene.streamedSanctuary ? streamedWorld?.sanctuaries[0] : nil
        let position = !scene.streamed ? run.character.position
            : room.map { CellPosition(x: $0.centerX, y: $0.hallFloorTopY + 1) } ?? streamedPosition
        let wand = scene.wand ?? run.wands.first ?? Wand()

        let depth = scene.streamed ? StreamedWorldMap.depth(forWorldY: position.y) : run.world.spawn.y - position.y

        return DisplayListState(
            version: scene.version,
            worldKind: scene.streamed ? .streamed : .cave,
            seed: scene.seed,
            runModifiers: run.modifiers,
            worldWidth: scene.streamed ? StreamedWorldMap.worldCells.x.count : run.size.width,
            worldHeight: scene.streamed ? StreamedWorldMap.worldCells.y.count : run.size.height,
            position: position,
            tick: scene.tick,
            depth: depth,
            cellsToExit: scene.showExitReadout && !scene.streamed ? max(0, run.cellsToExitBand) : nil,
            level: scene.showRunDetails ? run.level : nil,
            biomeName: scene.showRunDetails ? streamedWorld?.biomeName(at: position) ?? run.biomeName : nil,
            inStreamedSanctuary: room != nil,
            outcome: died ? .died : displayOutcome,
            health: died ? 0 : run.health,
            maxHealth: run.maxHealth,
            energy: scene.showRunDetails ? scene.levitationEnergy ?? run.character.levitationEnergy : nil,
            maxEnergy: scene.showRunDetails ? maxEnergy : nil,
            runGold: died ? 137 : scene.gold ?? run.runGold,
            flaskContents: scene.streamed ? streamedFlask.contents : run.flask.contents,
            flaskCapacity: scene.streamed ? streamedFlask.capacity : run.flask.capacity,
            kills: died ? scene.streamed ? 0 : 9 : run.runKills,
            playTimeTicks: died ? 7_500 : run.playTimeTicks,
            causeOfDeath: died ? "fire" : run.causeOfDeath?.displayName,
            sessionBestLevel: died && !scene.streamed ? 3 : 1,
            sessionBestDepth: died ? scene.streamed ? depth : 212 : 0,
            activePerks: run.activePerks.union(scene.activePerks),
            collectedBeacons: 0,
            warden: nil,
            selectedMaterial: scene.material,
            brushRadius: scene.brushRadius,
            explosionBrushSelected: scene.explosionBrush,
            discoveredMaterials: discovered,
            wand: wand,
            nextWandSlot: 0,
            secondaryWand: run.wands.count > 1 ? run.wands[1] : nil,
            manaPool: ManaPool(maximum: wand.manaMax, regenerationPerTick: wand.manaRegenPerTick,
                               startingMana: wand.manaMax),
            showCraftingGrid: scene.craftingGrid != nil,
            craftingAllowed: scene.craftingGrid != nil,
            craftingGrid: scene.craftingGrid ?? CraftingGrid(),
            worldMap: worldMap,
            streamedWorldMap: streamedWorldMap,
            framesPerSecond: scene.openDebug ? scene.framesPerSecond : nil,
            renderedChunks: scene.openDebug ? scene.renderedChunks : nil,
            errorMessage: scene.errorMessage,
            statusError: scene.statusError,
            worldMapOpen: scene.includeMap || scene.includeStreamedMap,
            streamedWorldMapView: scene.streamedMapView,
            inventoryOpen: scene.openInventory,
            materialPickerOpen: scene.openPicker,
            debugPanelOpen: scene.openDebug,
            hoverLabel: scene.material.wandName,
            touchControls: scene.touchControls,
            minimumTouchTarget: scene.minimumTouchTarget,
            sanctuaryState: sanctuary,
            wandEditMode: scene.wandEdit,
            wandEditBuffer: scene.wandEdit ? wand.slots : [],
            wandEditSourceSlot: scene.wandEdit ? 0 : nil,
            wandAssembly: scene.wandAssembly,
            pauseOpen: scene.pauseOpen,
            versionString: scene.versionString,
            saveSlotStatuses: scene.saveSlotStatuses,
            slotPicker: scene.slotPicker,
            slotConfirmation: scene.slotConfirmation,
            viewportWidth: canvas.width,
            viewportHeight: canvas.height,
            safeAreaInsets: scene.safeAreaInsets,
            playerBurning: run.playerStatuses[.burning] != nil,
            playerPoisoned: run.playerStatuses[.poisoned] != nil,
            playerFrozen: run.playerStatuses[.frozen] != nil,
            playerStunned: run.playerStatuses[.stunned] != nil,
            playerStatuses: run.playerStatuses,
            brushPointer: scene.brushOutline ? restingPointer(on: position, canvas: canvas) : nil,
            bossBar: scene.bossBar
        )
    }

    /// A mouse resting on `cell` in a view centered there, on the cell grid
    /// this canvas shows.
    private static func restingPointer(on cell: CellPosition, canvas: HUDCanvas) -> BrushPointer? {
        guard let grid = FixtureViewport(drawableWidth: Double(canvas.width),
                                         drawableHeight: Double(canvas.height), center: cell) else { return nil }
        let x = BrushOutline.canvasSpanX(cellX: cell.x, viewCenter: cell, columns: grid.columns, width: canvas.width)
        let y = BrushOutline.canvasSpanY(cellY: cell.y, viewCenter: cell, rows: grid.rows, height: canvas.height)
        let sample = BrushPointerSample(pointerCell: cell, canvasX: (x.lowerBound + x.upperBound) / 2,
                                        canvasY: (y.lowerBound + y.upperBound) / 2,
                                        viewCenter: cell, columns: grid.columns, rows: grid.rows)
        return BrushPointer(sample, paintHeld: false, paintCell: nil, hoverPreview: true)
    }

    private static func usageError(_ msg: String) -> Never {
        fputs("Error: \(msg)\n\n", stderr)
        printUsage()
        exit(1)
    }

    private static func printUsage() {
        print("""
        HUDRender v\(version) — Headless game-UI PNG renderer

        Usage: HUDRender --ref <sha> --out <png> [options]

        Required:
          --ref <sha>       Git commit SHA or tag (provenance, recorded in --json)
          --out <path>      Output PNG path

        Optional:
          --seed <N>        World seed (default: 42)
          --tick <N>        Simulation tick (default: 0)
          --width <W>       Output width (default: 480)
          --height <H>      Output height (default: 270)
          --material <M>    Selected material rawValue (default: 2 = sand)
          --json <path>     Write action-tag provenance JSON
          --map             Include world map overlay
          --inventory       Open the inventory panel
          --picker          Open the material picker
          --debug           Open the debug panel
          -h, --help        Show this help

        Screen catalog: HUDRender --catalog <dir>
          Writes one <screen-name>.png per HUD/menu screen into <dir>.
        """)
    }
}

HUDRender.main()