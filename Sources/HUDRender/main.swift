import Foundation
import GamePresentation
import SimulationCore

/// Headless HUD renderer. Draws the app's HUD tree (`GameUI.standard`) for a
/// cave state over black and writes a PNG; `--json` lists the drawn items in
/// HUD canvas pixels (see the `canvas` provenance entry).
/// Usage: HUDRender --ref <sha> --out <png> [--seed N] [--tick N] [--width W] [--height H] [--material M] [--json <path>] [--map] [--inventory] [--picker] [--debug]
struct HUDRender {
    static let version = "0.44.0"

    static func main() {
        let args = CommandLine.arguments.dropFirst()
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
        let state: DisplayListState
        do {
            state = try buildState(
                seed: seed,
                tick: tick,
                material: material,
                includeMap: includeMap,
                openInventory: openInventory,
                openPicker: openPicker,
                openDebug: openDebug,
                canvas: canvas
            )
        } catch {
            fatalError("Failed to build state: \(error)")
        }

        // Draw the standard HUD tree over an opaque black frame, as the app does.
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for i in stride(from: 3, to: pixels.count, by: 4) { pixels[i] = 255 }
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
                if case .fillRect(_, let color) = item, let frame = item.frame {
                    dict["color"] = ["r": color.r, "g": color.g, "b": color.b, "a": color.a]
                } else if case .strokeRect(_, let color, _) = item, let frame = item.frame {
                    dict["color"] = ["r": color.r, "g": color.g, "b": color.b, "a": color.a]
                } else if case .roundRect(_, let color, _) = item, let frame = item.frame {
                    dict["color"] = ["r": color.r, "g": color.g, "b": color.b, "a": color.a]
                } else if case .text(let rect, let runs, _) = item {
                    dict["rect"] = ["x": rect.x, "y": rect.y, "width": rect.width, "height": rect.height]
                    dict["text"] = runs.map { $0.text }.joined()
                    dict["bold"] = runs.first?.bold ?? false
                } else if case .swatch(_, let mat) = item, let frame = item.frame {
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

    private static func buildState(
        seed: UInt64,
        tick: UInt64,
        material: Material,
        includeMap: Bool,
        openInventory: Bool,
        openPicker: Bool,
        openDebug: Bool,
        canvas: HUDCanvas
    ) throws -> DisplayListState {
        // Create CaveRun which sets up world + simulation + character
        var run = try CaveRun(seed: seed, width: 256, height: 128)

        // Advance simulation for the requested number of ticks (no player input)
        for _ in 0..<tick {
            try run.advance(horizontal: 0, jump: false)
        }

        // Map CaveRun.Outcome to DisplayOutcome
        let displayOutcome: DisplayOutcome?
        switch run.outcome {
        case .playing: displayOutcome = .playing
        case .died: displayOutcome = .died
        }

        // Build optional WorldMap for headless rendering
        var worldMap: WorldMap?
        if includeMap {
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
                       spawn: run.world.spawn,
                       goal: run.world.goal)
            worldMap = map
        }

        // Build DisplayListState from CaveRun
        let position = run.character.position
        let wand = run.wands.first ?? Wand()
        // Materials present in the generated world stand in for the player's
        // discovered set (the app's `MaterialDiscovery` scans the world the same way).
        var discovered = Set<Material>()
        for chunk in run.simulation.snapshot.fullChunks {
            for material in chunk.cells where material != .empty { discovered.insert(material) }
        }

        return DisplayListState(
            version: version,
            worldKind: .cave,
            seed: seed,
            runModifiers: run.modifiers,
            worldWidth: run.size.width,
            worldHeight: run.size.height,
            position: position,
            tick: tick,
            depth: run.world.spawn.y - position.y,
            outcome: displayOutcome,
            health: run.health,
            maxHealth: run.maxHealth,
            energy: nil, // CaveRun doesn't track energy yet
            maxEnergy: nil,
            runGold: run.runGold,
            flaskContents: run.flask.contents,
            flaskCapacity: run.flask.capacity,
            kills: run.runKills,
            playTimeTicks: run.simulation.snapshot.tick - run.runStartTick,
            causeOfDeath: run.causeOfDeath?.displayName,
            sessionBestLevel: 1,
            sessionBestDepth: 0,
            collectedBeacons: 0,
            warden: nil,
            selectedMaterial: material,
            discoveredMaterials: discovered,
            wand: wand,
            nextWandSlot: 0,
            secondaryWand: run.wands.count > 1 ? run.wands[1] : nil,
            manaPool: ManaPool(maximum: wand.manaMax, regenerationPerTick: wand.manaRegenPerTick,
                               startingMana: wand.manaMax),
            showCraftingGrid: false,
            craftingAllowed: false,
            craftingGrid: CraftingGrid(),
            worldMap: worldMap,
            worldMapOpen: includeMap,
            inventoryOpen: openInventory,
            materialPickerOpen: openPicker,
            debugPanelOpen: openDebug,
            hoverLabel: material.wandName,
            viewportWidth: canvas.width,
            viewportHeight: canvas.height
        )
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
        """)
    }
}

HUDRender.main()