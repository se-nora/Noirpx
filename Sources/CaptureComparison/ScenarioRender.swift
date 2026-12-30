import Foundation
import GamePresentation
import SandboxScenarios
import SimulationCore

/// Headless render of one sandbox scenario: one frame every 2 ticks (30 fps
/// at the fixed 60 Hz tick), lit by the game's frame light sources
/// (`renderFrame`: emissive cells in the chunks around the character inside the
/// builder's 427-cell box, the blast flash fading with age, live emberwings,
/// the player light and the wand light) over the scenario's ambient
/// (`ambientLevel(of:)`), a Cave Run's exit boundary marker drawn after lighting,
/// the witch drawn in her run's pose after the upscale (`LitScene`),
/// the scenario title burned in as a caption; a streamed run, which has no
/// exit, shows the app's place and `Depth <n>` readout (`HudBar`) under the
/// caption, and a Cave Run frame shows the player's statuses there (`HudBar`)
/// while it carries one.
/// Frames go to `sink` one at a time; none are kept.
enum ScenarioRender {
    static let ticksPerFrame = 2
    static let framesPerSecond = 30
    /// Default ambient light of a scenario video, not of every one: a scenario
    /// can ask for the game's (`ambientLevel(of:)`). Brighter than the game's
    /// `RenderLightSource.defaultAmbientLevel` (0.15), at which unlit rock is
    /// nearly black and a crater cannot be told from the rock around it; at
    /// 0.5 rock, sand and empty cells stay distinct while fire and other light
    /// sources still visibly brighten their surroundings. The game keeps its own
    /// ambient.
    static let ambientLevel: Float = 0.5

    /// The ambient light the video of `scenario` is composited with.
    static func ambientLevel(of scenario: SandboxScenario) -> Float {
        switch scenario.videoAmbient {
        case .bright: return ambientLevel
        case .game: return RenderLightSource.defaultAmbientLevel
        }
    }

    /// Frames `render` produces for a time box of `durationTicks`.
    static func frameCount(durationTicks: Int) -> Int {
        (durationTicks + ticksPerFrame - 1) / ticksPerFrame
    }

    struct Result: Equatable {
        let frameCount: Int
        /// The runner's `fingerprint` after the last tick (the scenario's
        /// end-state fingerprint); rendering only reads state.
        let finalFingerprint: String
        /// Frames in which a visible chunk was not resident and was painted
        /// with `UnloadedChunkFill`; always 0 for a Cave Run.
        let framesWithUnloadedChunks: Int
    }

    /// Plays `scenario` for its whole time box. A frame is captured after every
    /// second tick and after the last tick, so the count is
    /// ceil(durationTicks / 2) and the last frame shows the final state.
    /// A Cave Run is framed by its fixed camera, a streamed run by a camera
    /// following the character.
    static func render(_ scenario: SandboxScenario, width: Int, height: Int,
                       sink: ([UInt8]) throws -> Void) throws -> Result {
        switch scenario.world {
        case .cave:
            return try renderCave(scenario, width: width, height: height, sink: sink)
        case .streamed(let streamed):
            return try renderStreamed(scenario, streamed: streamed, width: width, height: height, sink: sink)
        }
    }

    private static func renderCave(_ scenario: SandboxScenario, width: Int, height: Int,
                                   sink: ([UInt8]) throws -> Void) throws -> Result {
        var runner = try SandboxRunner(scenario: scenario)
        guard let viewport = caveViewport(runner.cave, width: width, height: height),
              let canvas = HUDCanvas(destinationWidth: width, destinationHeight: height) else {
            throw viewportFailure(scenario)
        }
        let readout = readoutUI(canvas: canvas)
        let captionBand = captionBandHeight(title: scenario.title, width: width, height: height)
        let topInset = (captionBand + canvas.pixelScale - 1) / canvas.pixelScale
        var frameCount = 0
        while !runner.isFinished {
            try runner.step()
            guard runner.tick % ticksPerFrame == 0 || runner.isFinished else { continue }
            let run = runner.run
            var pixels = frameCells(run, viewport: viewport, frame: UInt64(frameCount), ambient: ambientLevel(of: scenario))
                .image(width: width, height: height)
            let caption = captionList(title: captionTitle(scenario, health: run.health), width: width, height: height)
            DisplayListRaster.composite(onto: &pixels, caption)
            if let statusState = caveStatusState(run: run, canvas: canvas, topInset: topInset) {
                HeadlessHUD.composite(state: statusState, canvas: canvas, ui: readout,
                                      onto: &pixels, width: width, height: height)
            }
            try sink(pixels)
            frameCount += 1
        }
        return Result(frameCount: frameCount, finalFingerprint: runner.fingerprint, framesWithUnloadedChunks: 0)
    }

    /// Each frame follows the character: the viewport is centered on its
    /// camera center, clamped to the streamed world, and visible chunks the
    /// world does not hold as resident are painted as the game paints them.
    /// Over the caption, the HUD canvas for the frame size carries the place,
    /// depth and gold readout (`readoutState`, `readoutUI`) below the caption
    /// band.
    private static func renderStreamed(_ scenario: SandboxScenario, streamed: SandboxStreamedWorld,
                                       width: Int, height: Int,
                                       sink: ([UInt8]) throws -> Void) throws -> Result {
        guard let canvas = HUDCanvas(destinationWidth: width, destinationHeight: height) else {
            throw viewportFailure(scenario)
        }
        let readout = readoutUI(canvas: canvas)
        let captionBand = captionBandHeight(title: scenario.title, width: width, height: height)
        let topInset = (captionBand + canvas.pixelScale - 1) / canvas.pixelScale
        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        var frameCount = 0
        var framesWithUnloadedChunks = 0
        while !runner.isFinished {
            try runner.step()
            guard runner.tick % ticksPerFrame == 0 || runner.isFinished else { continue }
            let run = runner.run
            guard let viewport = streamedViewport(center: run.character.cameraCenter,
                                                  longEdgeCells: streamed.cameraLongEdgeCells,
                                                  width: width, height: height) else {
                throw viewportFailure(scenario)
            }
            var scene = streamedLitCells(run: run, viewport: viewport, frame: UInt64(frameCount),
                                         ambient: ambientLevel(of: scenario))
            if !fillUnloadedChunks(&scene.cells, viewport: viewport, residentChunks: run.residentChunks).isEmpty {
                framesWithUnloadedChunks += 1
            }
            var pixels = scene.image(width: width, height: height)
            let caption = captionList(title: captionTitle(scenario, health: run.vitals.health),
                                      width: width, height: height)
            DisplayListRaster.composite(onto: &pixels, caption)
            HeadlessHUD.composite(state: readoutState(run: run, canvas: canvas, topInset: topInset),
                                  canvas: canvas, ui: readout, onto: &pixels, width: width, height: height)
            try sink(pixels)
            frameCount += 1
        }
        return Result(frameCount: frameCount, finalFingerprint: runner.fingerprint,
                      framesWithUnloadedChunks: framesWithUnloadedChunks)
    }

    private static func viewportFailure(_ scenario: SandboxScenario) -> NSError {
        NSError(domain: "capture", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Failed to create viewport for \(scenario.id)"])
    }

    /// The fixed camera of a Cave Run on a `width` x `height` frame, clamped to
    /// the cave's world.
    static func caveViewport(_ cave: SandboxCaveWorld, width: Int, height: Int) -> FixtureViewport? {
        let worldBounds = FixtureViewport.CellRange(x: 0...cave.worldWidth - 1, y: 0...cave.worldHeight - 1)
        return FixtureViewport(drawableWidth: Double(width), drawableHeight: Double(height), center: cave.camera.center,
                               longEdgeCells: cave.camera.longEdgeCells, worldBounds: worldBounds)
    }

    /// The follow camera of a streamed run: `longEdgeCells` cells on the long
    /// edge of a `width` x `height` frame, centered on `center` and clamped so
    /// the view stays inside `StreamedWorld.worldCells`.
    static func streamedViewport(center: CellPosition, longEdgeCells: Int,
                                 width: Int, height: Int) -> FixtureViewport? {
        let cells = StreamedWorld.worldCells
        let worldBounds = FixtureViewport.CellRange(x: cells.minX...cells.maxX, y: cells.minY...cells.maxY)
        return FixtureViewport(drawableWidth: Double(width), drawableHeight: Double(height), center: center,
                               longEdgeCells: longEdgeCells, worldBounds: worldBounds)
    }

    /// Paints the visible chunks outside `residentChunks` in the viewport's
    /// cells (`columns` x `rows` RGBA, row 0 = top) with `UnloadedChunkFill`,
    /// the plan and projection `MetalRenderer` uses for a streamed world, and
    /// returns them. Column 0 is world x `center.x - columns / 2`, row 0 is
    /// world y `center.y + rows / 2 - 1`.
    static func fillUnloadedChunks(_ pixels: inout [UInt8], viewport: FixtureViewport,
                                   residentChunks: Set<ChunkPosition>) -> Set<ChunkPosition> {
        let unloaded = ChunkAtlasPlanner.plan(removed: [], dirty: [], allKeys: [], currentKeys: [],
                                              visibleRegion: viewport.visibleChunks,
                                              residentChunks: residentChunks).unloaded
        UnloadedChunkFill.apply(to: &pixels, columns: viewport.columns, rows: viewport.rows,
                                cameraX: viewport.center.x, cameraY: viewport.center.y, chunks: unloaded)
        return unloaded
    }

    /// One Cave Run frame's cells: `litCells` with the exit boundary row's
    /// `ExitBandMarker` drawn over them after lighting, projected through the
    /// viewport's camera and stepped by the simulation tick (`frame` is only the
    /// video frame index and never moves the pattern). The dashes are in front
    /// of the witch and the creatures.
    static func frameCells(_ run: CaveRun, viewport: FixtureViewport, frame: UInt64, ambient: Float) -> LitScene {
        var scene = litCells(run, viewport: viewport, frame: frame, ambient: ambient)
        let boundaryRow = run.exitBoundaryRow
        let tick = run.simulation.snapshot.tick
        ExitBandMarker.draw(into: &scene.cells, columns: viewport.columns, rows: viewport.rows,
                            boundaryRow: boundaryRow, tick: tick,
                            cameraX: viewport.center.x, cameraY: viewport.center.y)
        scene.witch.hideExitDashes(boundaryRow: boundaryRow, tick: tick)
        scene.figures.hideExitDashes(boundaryRow: boundaryRow, tick: tick)
        return scene
    }

    /// The camera's cells, the witch and the creatures under the lights of `renderFrame` over
    /// `ambient`, one RGBA pixel per cell, before upscale and caption.
    /// Empty cells show the level's biome background.
    static func litCells(_ run: CaveRun, viewport: FixtureViewport, frame: UInt64, ambient: Float) -> LitScene {
        lit(snapshot: run.simulation.snapshot, viewport: viewport, character: run.character,
            witch: run.witchBody, creatures: run.creatures, pickups: run.pickups, boss: run.boss, residentChunks: nil,
            background: .cave(run.biomeName), frame: frame, ambient: ambient)
    }

    /// The same for a streamed run, which has no boss; empty cells show the
    /// depth bands' backgrounds over the resident chunks. Visible
    /// chunks that are not resident still need `fillUnloadedChunks`.
    static func streamedLitCells(run: StreamedRun, viewport: FixtureViewport, frame: UInt64,
                                 ambient: Float) -> LitScene {
        lit(snapshot: run.snapshot, viewport: viewport, character: run.character,
            witch: run.witchBody, creatures: run.creatures, pickups: run.pickups, boss: nil,
            residentChunks: run.residentChunks,
            background: .streamed(generator: run.world.generator, residentChunks: run.residentChunks),
            frame: frame, ambient: ambient)
    }

    /// The HUD state of a streamed frame's readout: the place (`run`'s biome
    /// name, or `Sanctuary` inside one), the `Depth <n>` line of its character
    /// and the run's `Gold <n>`, on `canvas`, below a `topInset` (canvas pixels)
    /// that clears the caption band. It carries no meters, flask or wand, so `HudBar`
    /// draws the readout alone.
    static func readoutState(run: StreamedRun, canvas: HUDCanvas, topInset: Int) -> DisplayListState {
        DisplayListState(
            version: "",
            worldKind: .streamed,
            seed: 0,
            worldWidth: StreamedWorldMap.worldCells.x.count,
            worldHeight: StreamedWorldMap.worldCells.y.count,
            position: run.character.position,
            tick: 0,
            depth: StreamedWorldMap.depth(forWorldY: run.character.position.y),
            biomeName: run.biomeName,
            inStreamedSanctuary: run.sanctuaryIndex != nil,
            health: nil,
            maxHealth: nil,
            energy: nil,
            maxEnergy: nil,
            runGold: run.runGold,
            selectedMaterial: .sand,
            manaPool: ManaPool(maximum: 0, regenerationPerTick: 0, startingMana: 0),
            viewportWidth: canvas.width,
            viewportHeight: canvas.height,
            safeAreaInsets: HUDInsets(top: topInset)
        )
    }

    /// The HUD state of a Cave Run frame while the player carries a status: its
    /// statuses on `canvas`, below a `topInset` (canvas pixels) that clears the
    /// caption band, with no meters, flask or readout, so `HudBar` draws the
    /// status lines alone. Nil without a status: the frame draws no HUD.
    static func caveStatusState(run: CaveRun, canvas: HUDCanvas, topInset: Int) -> DisplayListState? {
        guard run.playerStatuses.count > 0 else { return nil }
        return DisplayListState(
            version: "",
            worldKind: .cave,
            seed: 0,
            worldWidth: run.size.width,
            worldHeight: run.size.height,
            position: run.character.position,
            tick: 0,
            health: nil,
            maxHealth: nil,
            energy: nil,
            maxEnergy: nil,
            selectedMaterial: .sand,
            manaPool: ManaPool(maximum: 0, regenerationPerTick: 0, startingMana: 0),
            viewportWidth: canvas.width,
            viewportHeight: canvas.height,
            safeAreaInsets: HUDInsets(top: topInset),
            playerStatuses: run.playerStatuses
        )
    }

    /// The part of `GameUI.standard` a capture draws: `HudBar`
    /// alone, built at scale 1 on `canvas` as the standard tree is.
    static func readoutUI(canvas: HUDCanvas) -> GameUI {
        var ui = GameUI(outputHeight: canvas.height, designHeight: canvas.height)
        ui.addChild(HudBar())
        return ui
    }

    /// The game's render frame of one tick, built on its own: no previous
    /// snapshot and no creature animation begun on an earlier tick. Impacted
    /// projectiles would also make light here, but the simulation never
    /// publishes them. `background` is the run's biome background.
    static func renderFrame(snapshot: SimulationSnapshot, character: FixtureCharacter, witch: WitchBody?,
                            creatures: [Creature], boss: BossEncounter? = nil,
                            background: BackgroundBiomeSource = .none) -> RenderFrame {
        var animationTracking = CreatureAnimationTracking()
        return RenderFrameBuilder.make(snapshot: snapshot, character: character,
                                       witch: witch, creatures: creatures, blastFlash: snapshot.blastFlash,
                                       projectileSnapshots: snapshot.projectiles, debrisSnapshots: snapshot.debris,
                                       rigidBodySnapshots: snapshot.rigidBodies,
                                       animationTracking: &animationTracking, boss: boss,
                                       background: background)
    }

    /// The light map of `renderFrame`'s light sources over `viewport`'s cells.
    /// `residentChunks` is the run's residency mask (nil for a cave run); the
    /// glint treats a cell outside it as unknown.
    static func frameLightMap(snapshot: SimulationSnapshot, viewport: FixtureViewport, character: FixtureCharacter,
                              witch: WitchBody?, creatures: [Creature], boss: BossEncounter? = nil,
                              residentChunks: Set<ChunkPosition>?,
                              background: BackgroundBiomeSource = .none) -> [UInt8] {
        let frame = renderFrame(snapshot: snapshot, character: character, witch: witch, creatures: creatures,
                                boss: boss, background: background)
        return FixturePixels.lightMapFromRenderFrame(renderFrame: frame, viewport: viewport,
                                                     snapshot: snapshot, residentChunks: residentChunks)
    }

    private static func lit(snapshot: SimulationSnapshot, viewport: FixtureViewport, character: FixtureCharacter,
                            witch: WitchBody, creatures: [Creature], pickups: [PickupEntity], boss: BossEncounter?,
                            residentChunks: Set<ChunkPosition>?,
                            background: BackgroundBiomeSource, frame: UInt64, ambient: Float) -> LitScene {
        let raster = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport,
                                             character: character, witch: RenderWitch(witch), creatures: creatures,
                                             pickups: pickups, boss: boss, frame: frame, background: background)
        let light = frameLightMap(snapshot: snapshot, viewport: viewport, character: character,
                                  witch: witch, creatures: creatures, boss: boss, residentChunks: residentChunks,
                                  background: background)
        return LitScene(raster: raster, lightMap: light, viewport: viewport, ambient: ambient)
    }

    /// The caption text of one frame: the scenario title, followed by the
    /// player's health when the scenario opts in with `showsPlayerHealth`.
    static func captionTitle(_ scenario: SandboxScenario, health: Int) -> String {
        scenario.showsPlayerHealth ? "\(scenario.title)  HP \(health)" : scenario.title
    }

    /// A translucent black band across the top with the title in white, at
    /// scale 2 when it fits the frame width and scale 1 otherwise.
    static func captionList(title: String, width: Int, height: Int) -> DisplayList {
        let caption = captionLayout(title: title, width: width)
        let band = DisplayRect(x: 0, y: 0, width: width, height: captionBandHeight(title: title, width: width, height: height))
        var list = DisplayList(width: width, height: height)
        list.append(.fillRect(rect: band, color: DisplayColor(r: 0, g: 0, b: 0, a: 160)))
        list.append(.text(rect: DisplayRect(x: captionPadding, y: 0, width: max(0, width - 2 * captionPadding),
                                            height: band.height),
                          runs: [DisplayTextRun(text: caption.text, color: .white, scale: caption.scale)],
                          baselineFromTop: BitmapFont.centeredBaseline(inHeight: band.height, scale: caption.scale)))
        return list
    }

    /// Height in frame pixels of `captionList`'s band.
    static func captionBandHeight(title: String, width: Int, height: Int) -> Int {
        min(BitmapFont.glyphHeight * captionLayout(title: title, width: width).scale + 2 * captionPadding, height)
    }

    private static let captionPadding = 6

    private static func captionLayout(title: String, width: Int) -> (text: String, scale: Int) {
        let text = BitmapFont.normalize(title)
        return (text, BitmapFont.textWidth(text, scale: 2) + 2 * captionPadding <= width ? 2 : 1)
    }
}

/// Chooses the ffmpeg executable for a scenario render: `explicit` first, then
/// a non-empty `NOIRPX_FFMPEG`, then `ffmpeg` on PATH. A chosen override must
/// be an existing executable file; an invalid one is an error, never a PATH
/// fallback.
enum FFmpegLocator {
    static let environmentVariable = "NOIRPX_FFMPEG"

    static func resolve(explicit: String?, environment: [String: String],
                        pathLookup: (String) -> String?) throws -> String {
        let override: (source: String, path: String)?
        if let explicit {
            override = ("ffmpegPath", explicit)
        } else if let path = environment[environmentVariable], !path.isEmpty {
            override = (environmentVariable, path)
        } else {
            override = nil
        }
        guard let override else {
            guard let found = pathLookup("ffmpeg") else { throw FFmpegLocatorError.notFoundInPath }
            return found
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: override.path, isDirectory: &isDirectory) else {
            throw FFmpegLocatorError.overrideMissing(source: override.source, path: override.path)
        }
        guard !isDirectory.boolValue, FileManager.default.isExecutableFile(atPath: override.path) else {
            throw FFmpegLocatorError.overrideNotExecutable(source: override.source, path: override.path)
        }
        return override.path
    }
}

enum FFmpegLocatorError: Error, Equatable, CustomStringConvertible {
    case overrideMissing(source: String, path: String)
    case overrideNotExecutable(source: String, path: String)
    case notFoundInPath

    var description: String {
        switch self {
        case .overrideMissing(let source, let path):
            return "ffmpeg override \(source)=\(path) does not exist; no PATH fallback"
        case .overrideNotExecutable(let source, let path):
            return "ffmpeg override \(source)=\(path) is not an executable file; no PATH fallback"
        case .notFoundInPath:
            return "ffmpeg not found in PATH. Install ffmpeg to render scenarios."
        }
    }
}

extension ScenarioCommand {
    /// Runs a parsed scenario command. Everything that can fail on arguments
    /// (catalog validity, the id, the ffmpeg executable chosen by
    /// `FFmpegLocator` from `ffmpegPath`, `environment`, and PATH) is checked
    /// before ffmpeg starts, so those errors create no file. A render or
    /// encode failure removes the partial output and the ffmpeg log.
    func execute(ffmpegPath: String? = nil,
                 environment: [String: String] = ProcessInfo.processInfo.environment) throws {
        try SandboxCatalog.validate()
        switch self {
        case .list:
            var lines = ""
            for scenario in SandboxCatalog.all {
                lines += "\(scenario.id)\t\(scenario.title)\t\(scenario.sourceFile)\n"
            }
            FileHandle.standardOutput.write(Data(lines.utf8))
        case .recordFingerprints(let directory):
            let changed = try FingerprintRecorder.record(into: directory)
            let summary = changed.isEmpty ? "fingerprints unchanged\n" : changed.map { "recorded \($0)\n" }.joined()
            FileHandle.standardOutput.write(Data(summary.utf8))
        case .render(let id, let outPath, let width, let height, let frames):
            guard let scenario = SandboxCatalog.scenario(id: id) else {
                throw ScenarioCommandError.unknownScenario(id)
            }
            let ffmpeg = try FFmpegLocator.resolve(explicit: ffmpegPath, environment: environment,
                                                   pathLookup: findExecutable)
            signal(SIGPIPE, SIG_IGN)
            let stream = try FFmpegStream(ffmpegPath: ffmpeg, width: width, height: height,
                                          framesPerSecond: ScenarioRender.framesPerSecond, outPath: outPath)
            var export = FrameExport(outPath: outPath, indices: frames,
                                     frameCount: ScenarioRender.frameCount(durationTicks: scenario.durationTicks))
            let result: ScenarioRender.Result
            do {
                var frameIndex = 0
                result = try ScenarioRender.render(scenario, width: width, height: height) { pixels in
                    try stream.write(pixels)
                    try export.capture(frameIndex: frameIndex, pixels: pixels, width: width, height: height)
                    frameIndex += 1
                }
                try stream.finish()
            } catch {
                export.discard()
                throw stream.abort(after: error)
            }
            let summary = "wrote \(outPath): \(scenario.id), \(result.frameCount) frames at \(ScenarioRender.framesPerSecond) fps\n"
            FileHandle.standardError.write(Data(summary.utf8))
            if let largest = frames.last, largest >= result.frameCount {
                export.discard()
                let first = frames.first { $0 >= result.frameCount } ?? largest
                throw ScenarioCommandError.frameIndexOutOfRange(index: first, frameCount: result.frameCount)
            }
            if !frames.isEmpty {
                let lines = zip(frames, export.writtenPaths).map { "wrote \($1): frame \($0)\n" }.joined()
                FileHandle.standardError.write(Data(lines.utf8))
            }
        }
    }
}

/// ffmpeg exited with a non-zero status; `log` is what it wrote to stderr.
struct FFmpegFailure: Error, CustomStringConvertible, LocalizedError {
    let status: Int32
    let log: String

    var description: String { "ffmpeg failed (status \(status)): \(log)" }
    var errorDescription: String? { description }
}

/// Streams raw RGBA frames into an ffmpeg H.264 encoder one frame at a time.
/// ffmpeg writes a hidden temporary sibling of the output, which replaces the
/// output only after a clean finish; on failure or interruption the temporary
/// file is deleted and an existing output stays untouched.
final class FFmpegStream {
    private let process = Process()
    private let input = Pipe()
    private let outPath: String
    private let partialPath: String
    private let errorLogPath: String
    private var interruptSources: [DispatchSourceSignal] = []
    /// A write hit a closed pipe: ffmpeg has exited or is exiting on its own.
    private var inputBroken = false

    init(ffmpegPath: String, width: Int, height: Int, framesPerSecond: Int, outPath: String) throws {
        let outURL = URL(fileURLWithPath: outPath)
        let pid = ProcessInfo.processInfo.processIdentifier
        self.outPath = outPath
        self.partialPath = outURL.deletingLastPathComponent()
            .appendingPathComponent(".\(outURL.deletingPathExtension().lastPathComponent).partial-\(pid).mp4").path
        self.errorLogPath = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("CaptureComparison-ffmpeg-\(pid)-\(UUID().uuidString).log").path
        guard FileManager.default.createFile(atPath: errorLogPath, contents: nil),
              let errorLog = FileHandle(forWritingAtPath: errorLogPath) else {
            throw NSError(domain: "capture", code: 6,
                          userInfo: [NSLocalizedDescriptionKey: "Cannot create ffmpeg log at \(errorLogPath)"])
        }
        process.executableURL = URL(fileURLWithPath: ffmpegPath)
        process.arguments = [
            "-y", "-loglevel", "error", "-nostats",
            "-f", "rawvideo", "-pix_fmt", "rgba", "-s", "\(width)x\(height)", "-r", String(framesPerSecond),
            "-i", "pipe:0",
            "-an", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "23",
            partialPath,
        ]
        process.standardInput = input
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errorLog
        do {
            try process.run()
        } catch {
            try? FileManager.default.removeItem(atPath: errorLogPath)
            throw NSError(domain: "capture", code: 6,
                          userInfo: [NSLocalizedDescriptionKey: "Failed to launch \(ffmpegPath): \(error)"])
        }
        try? errorLog.close()
        installInterruptCleanup()
    }

    /// Writes one frame; blocks while ffmpeg drains the pipe.
    func write(_ frame: [UInt8]) throws {
        do {
            try frame.withUnsafeBytes { try input.fileHandleForWriting.write(contentsOf: $0) }
        } catch {
            if Self.isBrokenPipe(error) { inputBroken = true }
            throw error
        }
    }

    /// True when `error`, or an error in its `NSUnderlyingErrorKey` chain, is
    /// EPIPE. A write to an exited ffmpeg fails as NSCocoaErrorDomain 512
    /// wrapping NSPOSIXErrorDomain 32 (SIGPIPE is ignored).
    static func isBrokenPipe(_ error: Error) -> Bool {
        if let posixError = error as? POSIXError, posixError.code == .EPIPE { return true }
        var current: NSError? = error as NSError
        while let nsError = current {
            if nsError.domain == NSPOSIXErrorDomain && nsError.code == Int(EPIPE) { return true }
            current = nsError.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }

    /// Closes the input, waits for ffmpeg, and moves the finished file into place.
    func finish() throws {
        try input.fileHandleForWriting.close()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw FFmpegFailure(status: process.terminationStatus, log: errorLog())
        }
        guard rename(partialPath, outPath) == 0 else {
            throw NSError(domain: "capture", code: 7,
                          userInfo: [NSLocalizedDescriptionKey: "Cannot move \(partialPath) to \(outPath): errno \(errno)"])
        }
        cleanUp()
    }

    /// Stops ffmpeg, deletes the partial output and the log, and returns the
    /// error to report. After a broken pipe ffmpeg is waited for, not
    /// terminated, and its own failure (status and log) replaces `error`;
    /// otherwise `error` is returned as it is.
    func abort(after error: Error) -> Error {
        try? input.fileHandleForWriting.close()
        if !inputBroken && process.isRunning { process.terminate() }
        process.waitUntilExit()
        try? FileManager.default.removeItem(atPath: partialPath)
        let reported: Error
        if inputBroken && process.terminationStatus != 0 {
            reported = FFmpegFailure(status: process.terminationStatus, log: errorLog())
        } else {
            reported = error
        }
        cleanUp()
        return reported
    }

    private func errorLog() -> String {
        let text = (try? String(contentsOfFile: errorLogPath, encoding: .utf8)) ?? ""
        return text.isEmpty ? "no ffmpeg output" : text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func cleanUp() {
        for source in interruptSources { source.cancel() }
        interruptSources = []
        try? FileManager.default.removeItem(atPath: errorLogPath)
    }

    /// On SIGINT or SIGTERM, delete the partial file and the log, then exit.
    private func installInterruptCleanup() {
        let partialPath = self.partialPath
        let errorLogPath = self.errorLogPath
        for signalNumber in [SIGINT, SIGTERM] {
            signal(signalNumber, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .global())
            source.setEventHandler {
                unlink(partialPath)
                unlink(errorLogPath)
                FileHandle.standardError.write(Data("Error: interrupted; removed partial output\n".utf8))
                exit(128 + signalNumber)
            }
            source.resume()
            interruptSources.append(source)
        }
    }
}
