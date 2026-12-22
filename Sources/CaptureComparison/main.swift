/// CaptureComparison - Headless video frame capture for Noirpx simulation.
/// The legacy capture renders the scripted beacon or cave run with the code
/// compiled into this binary and streams raw RGBA frames to stdout. It runs no
/// git command: --ref selects this mode and is otherwise ignored, and
/// --worktree only names the checkout whose Noirpx.xcodeproj supplies the HUD
/// version label.
///
/// Usage: CaptureComparison --ref <git-ref> [--seed <uint64>] [--ticks <int>] [--fps <int>] [--width <int>] [--height <int>] [--worktree <path>] [--world-type beacon|cave] [--hud] [--info]
///        CaptureComparison --list-scenarios | --scenario <id> --out <path.mp4> [--width <even>] [--height <even>] [--frames <list>] | --record-fingerprints <dir>

import Foundation
import SimulationCore
import GamePresentation

enum WorldType: String {
    case beacon
    case cave
}

struct Args {
    let seed: UInt64
    let ticks: Int
    let width: Int
    let height: Int
    let worktreePath: String
    let worldType: WorldType
    let hudEnabled: Bool
}

struct ParsedArgs {
    let args: Args
    let showInfo: Bool
}

enum LegacyArgumentError: Error, CustomStringConvertible {
    case missingRef
    case unknownOption(String)
    case missingValue(String)

    var description: String {
        switch self {
        case .missingRef: return "--ref <git-ref> is required"
        case .unknownOption(let option): return "unknown option: \(option)"
        case .missingValue(let option): return "\(option) needs a value"
        }
    }
}

func parseArgs() throws -> ParsedArgs {
    let args = CommandLine.arguments.dropFirst()
    var sawRef = false
    var seed: UInt64 = 42
    var ticks: Int = 300
    var width: Int = 800
    var height: Int = 450
    var worktreePath: String = FileManager.default.currentDirectoryPath
    var worldType: WorldType = .beacon
    var hudEnabled = false
    var showInfo = false

    var i = args.startIndex

    /// The argument after `option`; advances past it.
    func value(for option: String) throws -> String {
        i += 1
        guard i < args.endIndex else { throw LegacyArgumentError.missingValue(option) }
        return args[i]
    }

    while i < args.endIndex {
        let arg = args[i]
        switch arg {
        case "--ref": _ = try value(for: arg); sawRef = true
        case "--seed": seed = try UInt64(value(for: arg)) ?? 42
        case "--ticks": ticks = try Int(value(for: arg)) ?? 300
        case "--fps": _ = try value(for: arg)
        case "--width": width = try Int(value(for: arg)) ?? 800
        case "--height": height = try Int(value(for: arg)) ?? 450
        case "--worktree": worktreePath = try value(for: arg)
        case "--world-type": worldType = try WorldType(rawValue: value(for: arg)) ?? .beacon
        case "--hud": hudEnabled = true
        case "--info": showInfo = true
        default: throw LegacyArgumentError.unknownOption(arg)
        }
        i += 1
    }
    guard sawRef else { throw LegacyArgumentError.missingRef }
    return ParsedArgs(args: Args(seed: seed, ticks: ticks, width: width, height: height, worktreePath: worktreePath, worldType: worldType, hudEnabled: hudEnabled), showInfo: showInfo)
}

/// Maps a `BeaconRun` outcome onto the display list outcome enum.
func displayOutcome(_ outcome: BeaconRun.Outcome) -> DisplayOutcome {
    switch outcome {
    case .playing: return .playing
    case .won: return .won
    case .fell: return .fell
    case .exhausted: return .exhausted
    }
}

/// Maps a `ChimeWarden` to `DisplayWarden`.
func displayWarden(_ warden: ChimeWarden) -> DisplayWarden {
    DisplayWarden(
        alive: warden.alive,
        shield: warden.shield,
        burning: warden.burning,
        lastHazardName: warden.lastHazard?.rawValue
    )
}

// MARK: - BeaconRun Capture

struct BeaconCapture {
    let width: Int
    let height: Int
    let seed: UInt64
    let version: String
    let hudEnabled: Bool
    let viewport: FixtureViewport
    var character: FixtureCharacter
    var challenge: BeaconRun?
    var simulation: Simulation

    init(width: Int, height: Int, seed: UInt64, version: String, hudEnabled: Bool) throws {
        self.width = width
        self.height = height
        self.seed = seed
        self.version = version
        self.hudEnabled = hudEnabled
        let run = try BeaconRun(seed: seed)
        self.challenge = run
        self.character = run.character
        let cameraCenter = CellPosition(x: character.position.x + FixtureCharacter.width / 2, y: character.position.y + FixtureCharacter.height / 2)
        // BeaconRun floor spans x: -40...160; vertical playable range y: -20...20 (fall limit -20).
        let worldBounds = FixtureViewport.CellRange(x: -40...160, y: -20...20)
        guard let vp = FixtureViewport(drawableWidth: Double(width), drawableHeight: Double(height),
                                        center: cameraCenter, longEdgeCells: 200, worldBounds: worldBounds) else {
            throw NSError(domain: "capture", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to create viewport"])
        }
        self.viewport = vp
        self.simulation = run.simulation
    }

    mutating func captureFrame() -> [UInt8] {
        let (pixels, _) = FixturePixels.rasterize(snapshot: simulation.snapshot, viewport: viewport, character: character)
        var lit = pixels
        let light = FixturePixels.lightMap(snapshot: simulation.snapshot, viewport: viewport, character: character)
        FixturePixels.applyLightMap(to: &lit, lightMap: light, width: viewport.columns, height: viewport.rows, ambient: RenderLightSource.defaultAmbientLevel)
        // Upscale the game view to output resolution, then draw the app's HUD tree over it
        // through the HUD canvas (`HeadlessHUD`), so frames show the HUD the launched game shows.
        var outPixels = upscaleNearest(lit, fromWidth: viewport.columns, fromHeight: viewport.rows, toWidth: width, toHeight: height)
        guard hudEnabled else { return outPixels }
        guard let run = challenge else { return outPixels }
        // The HUD canvas for the output size, as the app builds it for its drawable.
        guard let canvas = HUDCanvas(destinationWidth: width, destinationHeight: height) else { return outPixels }
        let collectedBeacons = run.collected.filter { $0 }.count
        let state = DisplayListState(
            version: version,
            worldKind: .beacon,
            seed: seed,
            runModifiers: .none, // BeaconRun doesn't have modifiers
            worldWidth: 200,  // BeaconRun floor width
            worldHeight: 40,  // BeaconRun floor height
            position: character.position,
            tick: simulation.snapshot.tick,
            depth: nil,
            outcome: displayOutcome(run.outcome),
            health: nil,
            maxHealth: nil,
            energy: nil,
            maxEnergy: nil,
            collectedBeacons: collectedBeacons,
            warden: displayWarden(run.warden),
            selectedMaterial: .sand,
            wand: Wand(),
            manaPool: ManaPool(),
            showCraftingGrid: false,
            craftingAllowed: false,
            craftingGrid: CraftingGrid(),
            viewportWidth: canvas.width,
            viewportHeight: canvas.height
        )
        HeadlessHUD.composite(state: state, canvas: canvas, onto: &outPixels, width: width, height: height)
        return outPixels
    }

    mutating func advanceTick(horizontal: Int, jump: Bool, pulse: Bool) throws {
        let activeChunks = viewport.activeChunks
        guard var run = challenge else { return }
        try run.advance(horizontal: horizontal, jump: jump, pulse: pulse, activeChunks: activeChunks)
        self.challenge = run
        self.character = run.character
        self.simulation = run.simulation
    }

    mutating func runAuto(ticks: Int) throws -> [[UInt8]] {
        var frames: [[UInt8]] = []
        frames.reserveCapacity(ticks)
        for tick in 0..<ticks {
            frames.append(captureFrame())
            let horizontal: Int = 1
            let jump = (tick % 60 == 0)
            let pulse = (tick % 120 == 0)
            try advanceTick(horizontal: horizontal, jump: jump, pulse: pulse)
        }
        return frames
    }
}

// MARK: - CaveWorld Capture with Gameplay

struct CaveCapture {
    let width: Int
    let height: Int
    let seed: UInt64
    let version: String
    let hudEnabled: Bool
    let viewport: FixtureViewport
    var caveRun: CaveRun
    var frameCount: UInt64 = 0

    init(width: Int, height: Int, seed: UInt64, version: String, hudEnabled: Bool) throws {
        self.width = width
        self.height = height
        self.seed = seed
        self.version = version
        self.hudEnabled = hudEnabled

        // Create CaveRun which includes character, world, creatures, wands, etc.
        self.caveRun = try CaveRun(seed: seed, width: 256, height: 128)

        let cameraCenter = CellPosition(x: caveRun.character.position.x + FixtureCharacter.width / 2, y: caveRun.character.position.y + FixtureCharacter.height / 2)
        // CaveRun 256×128 centered at origin: x ∈ [-128, 127], y ∈ [-64, 63]
        let worldBounds = FixtureViewport.CellRange(x: -128...127, y: -64...63)

        guard let vp = FixtureViewport(drawableWidth: Double(width), drawableHeight: Double(height),
                                        center: cameraCenter, longEdgeCells: 200, worldBounds: worldBounds) else {
            throw NSError(domain: "capture", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to create viewport"])
        }
        self.viewport = vp
    }

    mutating func captureFrame() -> [UInt8] {
        let frame = frameCount
        frameCount += 1

        let (pixels, _) = FixturePixels.rasterize(snapshot: caveRun.simulation.snapshot, viewport: viewport, character: caveRun.character,
                                                  pickups: caveRun.pickups, boss: caveRun.boss, frame: frame,
                                                  background: .cave(caveRun.biomeName))
        var lit = pixels
        let light = FixturePixels.lightMap(snapshot: caveRun.simulation.snapshot, viewport: viewport, character: caveRun.character)
        FixturePixels.applyLightMap(to: &lit, lightMap: light, width: viewport.columns, height: viewport.rows, ambient: RenderLightSource.defaultAmbientLevel)
        // Upscale the game view to output resolution, then draw the app's HUD tree over it
        // through the HUD canvas (`HeadlessHUD`), so frames show the HUD the launched game shows.
        var outPixels = upscaleNearest(lit, fromWidth: viewport.columns, fromHeight: viewport.rows, toWidth: width, toHeight: height)
        guard hudEnabled else { return outPixels }
        // The HUD canvas for the output size, as the app builds it for its drawable.
        guard let canvas = HUDCanvas(destinationWidth: width, destinationHeight: height) else { return outPixels }

        // Build HUD state from CaveRun
        let activeWand = caveRun.activeWand
        var manaPool = ManaPool()
        manaPool.maximum = activeWand.manaMax
        manaPool.regenerationPerTick = activeWand.manaRegenPerTick
        // ManaPool tracks current; we'll use wand's current mana if available
        // CaveRun doesn't expose a ManaPool directly, so we construct a display one

        let state = DisplayListState(
            version: version,
            worldKind: .cave,
            seed: seed,
            runModifiers: caveRun.modifiers,
            worldWidth: 256,
            worldHeight: 128,
            position: caveRun.character.position,
            tick: caveRun.simulation.snapshot.tick,
            depth: 0,
            outcome: caveRun.outcome == .playing ? .playing : .died,
            health: caveRun.health,
            maxHealth: caveRun.maxHealth + caveRun.perkMaxHealthBonus,
            energy: Int(caveRun.character.levitationEnergy),
            maxEnergy: caveRun.character.effectiveMaxLevitationEnergy,
            runGold: caveRun.runGold,
            flaskContents: caveRun.flask.contents,
            flaskCapacity: caveRun.flask.capacity,
            collectedBeacons: 0,
            warden: nil,
            selectedMaterial: .sand,
            wand: activeWand,
            manaPool: manaPool,
            showCraftingGrid: false,
            craftingAllowed: false,
            craftingGrid: CraftingGrid(),
            viewportWidth: canvas.width,
            viewportHeight: canvas.height
        )
        HeadlessHUD.composite(state: state, canvas: canvas, onto: &outPixels, width: width, height: height)
        return outPixels
    }

    mutating func advanceTick(horizontal: Int, jump: Bool, heldJump: Bool, paintMaterial: Material?, paintPosition: CellPosition?, castSpell: Bool, castTarget: CellPosition?) throws {
        let activeChunks = viewport.activeChunks

        // Handle painting before the tick advance
        if let paintMat = paintMaterial, let paintPos = paintPosition {
            try caveRun.paint(paintMat, at: paintPos)
        }

        // Handle spell casting before the tick advance
        if castSpell, let target = castTarget {
            if let blueprint = caveRun.activeWand.slots[caveRun.activeWand.activeSlotIndex]?.blueprint {
                try caveRun.castSpell(blueprint: blueprint, target: target)
            }
        }

        // Advance the cave run with player input
        try caveRun.advance(horizontal: horizontal, jump: jump, heldJump: heldJump, activeChunks: activeChunks)
    }

    mutating func runAuto(ticks: Int) throws -> [[UInt8]] {
        var frames: [[UInt8]] = []
        frames.reserveCapacity(ticks)

        // Gameplay script: elaborate playthrough demonstrating Cave Run features
        for tick in 0..<ticks {
            frames.append(captureFrame())

            // Simulate player behavior
            var horizontal = 0
            var jump = false
            var heldJump = false
            var paintMaterial: Material? = nil
            var paintPosition: CellPosition? = nil
            var castSpell = false
            var castTarget: CellPosition? = nil

            let char = caveRun.character
            let charCenterX = char.position.x + FixtureCharacter.width / 2
            let charCenterY = char.position.y + FixtureCharacter.height / 2

            // Phase 1 (0-600): Explore rightward, learn movement
            if tick < 600 {
                horizontal = 1
                if tick % 60 == 10 { jump = true }
                if tick % 120 == 20 && tick < 500 {
                    paintMaterial = .sand
                    paintPosition = CellPosition(x: charCenterX, y: char.position.y + FixtureCharacter.height + 1)
                }
            }
            // Phase 2 (600-1200): Platforming, vertical exploration, wand use
            else if tick < 1200 {
                horizontal = (tick / 30) % 2 == 0 ? 1 : -1  // Weave left/right
                if tick % 45 == 5 { jump = true }
                if tick % 45 == 25 { heldJump = true }  // Levitation demo
                if tick % 180 == 60 && tick < 1000 {
                    paintMaterial = .water
                    paintPosition = CellPosition(x: charCenterX + 3, y: charCenterY - 2)
                }
                if tick % 200 == 70 {
                    castSpell = true
                    castTarget = CellPosition(x: charCenterX + 12, y: charCenterY)
                }
            }
            // Phase 3 (1200-1800): Combat demo, material interactions
            else if tick < 1800 {
                horizontal = 1
                if tick % 50 == 0 { jump = true }
                if tick % 90 == 10 {
                    paintMaterial = .oil
                    paintPosition = CellPosition(x: charCenterX + 2, y: charCenterY)
                }
                if tick % 90 == 40 {
                    paintMaterial = .fire
                    paintPosition = CellPosition(x: charCenterX + 2, y: charCenterY)
                }
                if tick % 150 == 20 {
                    castSpell = true
                    castTarget = CellPosition(x: charCenterX + 18, y: charCenterY - 1)
                }
                if tick % 150 == 95 {
                    castSpell = true
                    castTarget = CellPosition(x: charCenterX + 15, y: charCenterY + 3)
                }
            }
            // Phase 4 (1800-2400): Deep descent, sanctuary approach
            else if tick < 2400 {
                horizontal = (tick / 40) % 2 == 0 ? 1 : -1
                if tick % 40 == 0 { jump = true }
                if tick % 80 == 30 { heldJump = true }
                if tick % 120 == 10 {
                    paintMaterial = .sand
                    paintPosition = CellPosition(x: charCenterX, y: char.position.y + FixtureCharacter.height + 1)
                }
                if tick % 120 == 70 {
                    paintMaterial = .magicLiquid
                    paintPosition = CellPosition(x: charCenterX + 4, y: charCenterY)
                }
                if tick % 180 == 40 {
                    castSpell = true
                    castTarget = CellPosition(x: charCenterX + 20, y: charCenterY - 2)
                }
            }
            // Phase 5 (2400-3000): Mastery showcase
            else if tick < 3000 {
                horizontal = 1
                if tick % 30 == 0 { jump = true }
                if tick % 60 == 15 { heldJump = true }
                if tick % 100 == 20 {
                    paintMaterial = .lava
                    paintPosition = CellPosition(x: charCenterX + 3, y: charCenterY + 2)
                }
                if tick % 100 == 60 {
                    paintMaterial = .water
                    paintPosition = CellPosition(x: charCenterX + 3, y: charCenterY + 2)
                }
                if tick % 120 == 30 {
                    castSpell = true
                    castTarget = CellPosition(x: charCenterX + 25, y: charCenterY)
                }
                if tick % 120 == 90 {
                    castSpell = true
                    castTarget = CellPosition(x: charCenterX + 10, y: charCenterY - 5)
                }
            }
            // Phase 6 (3000+): Free exploration until end
            else {
                horizontal = (tick / 50) % 3 == 0 ? -1 : 1
                if tick % 50 == 0 { jump = true }
                if tick % 100 == 25 { heldJump = true }
                if tick % 150 == 10 {
                    castSpell = true
                    castTarget = CellPosition(x: charCenterX + 15, y: charCenterY)
                }
            }

            try advanceTick(horizontal: horizontal, jump: jump, heldJump: heldJump, paintMaterial: paintMaterial, paintPosition: paintPosition, castSpell: castSpell, castTarget: castTarget)

            // Stop if the run ended
            if caveRun.outcome != .playing {
                break
            }
        }
        return frames
    }
}

// MARK: - Common

/// Streams the captured frames to stdout as raw RGBA.
func writeFramesToStdout(_ frames: [[UInt8]]) throws {
    guard !frames.isEmpty else {
        throw NSError(domain: "capture", code: 4,
                      userInfo: [NSLocalizedDescriptionKey: "No frames captured"])
    }
    let stdout = FileHandle.standardOutput
    for frame in frames {
        frame.withUnsafeBytes { buffer in
            try? stdout.write(contentsOf: buffer)
        }
    }
}

/// Nearest-neighbor upscale of RGBA pixels from (fromW × fromH) to (toW × toH).
/// Crisp (no interpolation), matching MetalRenderer's nearest sampling so the
/// cell grid and HUD scale cleanly to production resolution.
func upscaleNearest(_ pixels: [UInt8], fromWidth: Int, fromHeight: Int,
                    toWidth: Int, toHeight: Int) -> [UInt8] {
    precondition(pixels.count == fromWidth * fromHeight * 4)
    var out = [UInt8](repeating: 0, count: toWidth * toHeight * 4)
    let xScale = Double(fromWidth) / Double(toWidth)
    let yScale = Double(fromHeight) / Double(toHeight)
    for y in 0..<toHeight {
        let sy = Int(Double(y) * yScale)
        let srcRow = sy * fromWidth
        let dstRow = y * toWidth
        for x in 0..<toWidth {
            let sx = Int(Double(x) * xScale)
            let srcIdx = (srcRow + sx) * 4
            let dstIdx = (dstRow + x) * 4
            out[dstIdx] = pixels[srcIdx]
            out[dstIdx + 1] = pixels[srcIdx + 1]
            out[dstIdx + 2] = pixels[srcIdx + 2]
            out[dstIdx + 3] = pixels[srcIdx + 3]
        }
    }
    return out
}

/// Locate an executable on PATH via /usr/bin/which.
func findExecutable(_ name: String) -> String? {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/which")
    process.arguments = [name]
    let pipe = Pipe()
    process.standardOutput = pipe
    do {
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    } catch {
        return nil
    }
}

func printUsage() {
    let stderr = FileHandle.standardError
    let msg = """
Usage: CaptureComparison --ref <git-ref> [--seed <uint64>] [--ticks <int>] [--fps <int>] [--width <int>] [--height <int>] [--worktree <path>] [--world-type beacon|cave] [--hud] [--info]
       CaptureComparison --list-scenarios | --scenario <id> --out <path.mp4> [--width <even>] [--height <even>] [--frames <list>] | --record-fingerprints <dir>
  --ref           Required; selects this capture mode. Ignored otherwise: no git command runs; the binary renders the code it was built from
  --seed          Simulation seed (default: 42)
  --ticks         Ticks to simulate (default: 300)
  --fps           Accepted and ignored (raw output carries no frame rate)
  --width         Video width (default: 800)
  --height        Video height (default: 450)
  --worktree      Directory whose Noirpx.xcodeproj supplies the --hud version label (default: current directory)
  --world-type    World type: beacon or cave (default: beacon)
  --hud           Draw the app's HUD (GameUI.standard) onto every captured frame (default: off)
  --info          Print viewport info and exit
  --frames        With --scenario: also write the listed zero-based video frames (e.g. 0,15,30-32) as <out stem>.frame-<NN>.png beside the MP4
"""
    stderr.write(msg.data(using: .utf8)!)
}

func printError(_ message: String) {
    let stderr = FileHandle.standardError
    stderr.write(("Error: \(message)\n").data(using: .utf8)!)
}

/// Reads MARKETING_VERSION from the worktree's Xcode project, matching the
/// version shown by the live app HUD. Falls back to "unknown".
func loadVersion(at worktreePath: String) -> String {
    let pbxprojPath = worktreePath.appending("/Noirpx.xcodeproj/project.pbxproj")
    guard let content = try? String(contentsOfFile: pbxprojPath, encoding: .utf8) else { return "unknown" }
    guard let match = content.firstMatch(of: /MARKETING_VERSION\s*=\s*([0-9]+\.[0-9]+\.[0-9]+)/) else {
        return "unknown"
    }
    return String(match.output.1)
}

func main() throws {
    if let command = try ScenarioCommand.parse(Array(CommandLine.arguments.dropFirst())) {
        try command.execute()
        return
    }
    let parsed: ParsedArgs
    do {
        parsed = try parseArgs()
    } catch {
        printError("\(error)")
        printUsage()
        exit(1)
    }
    let args = parsed.args
    let showInfo = parsed.showInfo

    let version = loadVersion(at: args.worktreePath)

    switch args.worldType {
    case .beacon:
        let capture = try BeaconCapture(width: args.width, height: args.height, seed: args.seed,
                                        version: version, hudEnabled: args.hudEnabled)
        if showInfo {
            let outBytes = args.width * args.height * 4
            let info = "WIDTH=\(args.width)\nHEIGHT=\(args.height)\nBYTES_PER_FRAME=\(outBytes)\n"
            FileHandle.standardOutput.write(info.data(using: .utf8)!)
            return
        }
        var mutableCapture = capture
        let frames = try mutableCapture.runAuto(ticks: args.ticks)
        try writeFramesToStdout(frames)

    case .cave:
        let capture = try CaveCapture(width: args.width, height: args.height, seed: args.seed,
                                      version: version, hudEnabled: args.hudEnabled)
        if showInfo {
            let outBytes = args.width * args.height * 4
            let info = "WIDTH=\(args.width)\nHEIGHT=\(args.height)\nBYTES_PER_FRAME=\(outBytes)\n"
            FileHandle.standardOutput.write(info.data(using: .utf8)!)
            return
        }
        var mutableCapture = capture
        let frames = try mutableCapture.runAuto(ticks: args.ticks)
        try writeFramesToStdout(frames)
    }
}

do {
    try main()
} catch {
    printError("\(error)")
    exit(1)
}