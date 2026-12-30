import MetalKit
import XCTest
@testable import GamePresentation
@testable import Noirpx
@testable import SimulationCore

/// Scenes and comparisons for tests that draw frames with the real renderer into
/// an offscreen target and compare them with `RenderGraph.image`.
///
/// `image` lights the world per cell while Metal samples the light map linearly,
/// so world pixels differ under a light gradient by design. Lit scenes therefore
/// compare only the pixels of the witch and the creatures; whatever hides them is
/// compared under uniform light.
@MainActor
class MetalPictureTestCase: XCTestCase {
    /// Largest accepted per-channel difference between Metal and the CPU.
    static let tolerance = 2

    let player = CellPosition(x: -37, y: -90)
    let camera = CellPosition(x: -30, y: -85)
    var playerCenter: CellPosition { CellPosition(x: player.x + 2, y: player.y + 4) }

    // MARK: - Scenes

    /// A creature that stands still, facing right.
    func creature(_ kind: Creature.Kind, id: UInt64 = 1, at position: CellPosition,
                  animationState: CreatureAnimationState = .idle, animationEntryTick: UInt64 = 0,
                  hitFlashTicks: UInt8 = 0, isFrozen: Bool = false) -> RenderCreature {
        published(Creature(id: id, kind: kind, position: position), animationState: animationState,
                  animationEntryTick: animationEntryTick, hitFlashTicks: hitFlashTicks, isFrozen: isFrozen)
    }

    /// `source` as a frame carries it, facing right.
    func published(_ source: Creature, animationState: CreatureAnimationState = .idle, animationEntryTick: UInt64 = 0,
                   hitFlashTicks: UInt8 = 0, isFrozen: Bool = false) -> RenderCreature {
        var joints = [FixedPoint](repeating: .zero, count: CreatureAnatomy.anatomy(for: source.kind).joints.count)
        CreatureMotion.writeWorldPose(of: source, into: &joints)
        return RenderCreature(id: source.id, position: source.position, kind: source.kind, velocity: .zero,
                              animationState: animationState, animationEntryTick: animationEntryTick, facing: 1,
                              hitFlashTicks: hitFlashTicks, joints: joints, isFrozen: isFrozen)
    }

    func ambient(_ level: Float) -> RenderLightSource {
        RenderLightSource(id: 0, type: .ambient, position: CellPosition(x: 0, y: 0), color: SIMD3<Float>(1, 1, 1),
                          radius: 1, castsOcclusion: false, intensity: level, shadowSoftness: 0)
    }

    /// Nine cells around `center`, a quarter of the way through the flash.
    func flash(tick: UInt64, around center: CellPosition) -> BlastFlash {
        let cells = (-1...1).flatMap { dy in
            (-1...1).map { dx in CellPosition(x: center.x + dx, y: center.y + dy) }
        }
        return BlastFlash(cells: cells, tick: tick - BlastFlash.maxLifetimeTicks / 4)
    }

    func frame(tick: UInt64, lights: [RenderLightSource], witch: RenderWitch? = nil,
               target: SIMD2<Float>? = nil, creatures: [RenderCreature] = [],
               emitters: [RenderParticleEmitter] = [], projectiles: [ProjectileSnapshot] = [],
               debris: [DebrisParticleSnapshot] = [], blastFlash: BlastFlash = BlastFlash(cells: [], tick: 0),
               pickups: [RenderPickup] = [], boss: RenderBoss? = nil,
               exitBoundaryRow: Int? = nil) -> RenderFrame {
        RenderFrame(
            creatures: creatures, particleEmitters: emitters, lightSources: lights,
            camera: CameraData(targetCenter: target ?? SIMD2(Float(camera.x), Float(camera.y))), tick: tick,
            projectiles: projectiles, debris: debris, blastFlash: blastFlash, pickups: pickups, boss: boss,
            exitBoundaryRow: exitBoundaryRow, witch: witch ?? RenderWitch(WitchBody(at: player)),
            playerPosition: player
        )
    }

    /// Solid ground under her feet across the view.
    func floorSnapshot() -> SimulationSnapshot {
        var cells: [CellPosition: Material] = [:]
        for x in (camera.x - 40)...(camera.x + 40) {
            for y in (player.y - 4)..<player.y { cells[CellPosition(x: x, y: y)] = .solid }
        }
        return snapshot(cells)
    }

    /// `cells` over the cells of `base`, or over an empty world. Pitch burns.
    func snapshot(_ cells: [CellPosition: Material],
                  over base: SimulationSnapshot? = nil) -> SimulationSnapshot {
        var chunks: [ChunkPosition: ChunkSnapshot] = [:]
        for chunk in base?.chunks.fullChunks ?? [] { chunks[chunk.position] = chunk }
        for (position, chunkCells) in Dictionary(grouping: cells, by: { SimulationGrid.locate($0.key).0 }) {
            var materials = chunks[position].map { Array($0.cells) }
                ?? Array(repeating: .empty, count: SimulationGrid.cellCount)
            var thermal = chunks[position].map { Array($0.thermalStates) }
                ?? Array(repeating: .zero, count: SimulationGrid.cellCount)
            for (cell, material) in chunkCells {
                let index = SimulationGrid.locate(cell).1
                materials[index] = material
                thermal[index].isBurning = material == .pitch
            }
            chunks[position] = ChunkSnapshot(position: position, cells: materials, thermalStates: thermal)
        }
        return SimulationSnapshot(tick: base?.tick ?? 4, seed: 1, randomState: 1, chunks: Array(chunks.values),
                                  blastFlash: BlastFlash(cells: [], tick: 0), projectiles: [], debris: [],
                                  rigidBodies: [])
    }

    // MARK: - Comparison

    func largestDifference(at pixels: [Pixel], _ first: Picture, _ second: Picture) -> Int {
        pixels.reduce(0) { largest, pixel in
            let one = first.pixel(atX: pixel.x, y: pixel.y), other = second.pixel(atX: pixel.x, y: pixel.y)
            return (0..<3).reduce(largest) { max($0, abs(Int(one[$1]) - Int(other[$1]))) }
        }
    }

    /// At `pixels`, `screen` shows the HUD blended over the CPU picture.
    func assertHUDIsBlended(at pixels: [Pixel], _ screen: Picture, _ reference: MetalPictureReference) {
        for pixel in pixels {
            let top = reference.hud.pixel(atX: pixel.x, y: pixel.y)
            let below = reference.image.pixel(atX: pixel.x, y: pixel.y)
            let seen = screen.pixel(atX: pixel.x, y: pixel.y)
            for channel in 0..<3 {
                let expected = (Int(top[channel]) * Int(top.w) + Int(below[channel]) * (255 - Int(top.w))) / 255
                XCTAssertLessThanOrEqual(abs(Int(seen[channel]) - expected), Self.tolerance, "\(pixel)")
            }
        }
    }
}

/// An output pixel, row 0 on top.
struct Pixel: Hashable {
    let x: Int
    let y: Int
}

/// RGBA pixels, row 0 on top.
struct Picture {
    let bytes: [UInt8]
    let width: Int
    var height: Int { bytes.count / 4 / width }

    init(_ bytes: [UInt8], width: Int) {
        self.bytes = bytes
        self.width = width
    }

    func pixel(atX x: Int, y: Int) -> SIMD4<UInt8> {
        let offset = (y * width + x) * 4
        return SIMD4(bytes[offset], bytes[offset + 1], bytes[offset + 2], bytes[offset + 3])
    }

    func brightness(at pixel: Pixel) -> Int {
        let color = self.pixel(atX: pixel.x, y: pixel.y)
        return Int(color.x) + Int(color.y) + Int(color.z)
    }
}

/// What the CPU draws for one frame, and which pixels are the witch's and the creatures'.
struct MetalPictureReference {
    let viewport: FixtureViewport
    let image: Picture
    /// The HUD at output resolution, straight alpha.
    let hud: Picture
    let layers: [LayerOutput]
    /// Her picture with nothing in front of it.
    let bare: WitchLayer
    let resolved: WitchLayer
    /// The creatures' pictures with nothing in front of them.
    let bareFigures: CreatureFigureLayer
    let resolvedFigures: CreatureFigureLayer

    /// The output pixels on her picture, or on her free hat's, whose texel
    /// `isIncluded` accepts, the ones the HUD covers or the ones it leaves uncovered.
    func pixels(ofHat: Bool = false, underHUD: Bool = false,
                where isIncluded: (_ bare: SIMD4<UInt8>, _ resolved: SIMD4<UInt8>) -> Bool) -> [Pixel] {
        let bareTexels = Picture(ofHat ? bare.hatPixels : bare.pixels, width: WitchRasterizer.width)
        let resolvedTexels = Picture(ofHat ? resolved.hatPixels : resolved.pixels, width: WitchRasterizer.width)
        var pixels: [Pixel] = []
        for y in 0..<image.height {
            for x in 0..<image.width {
                guard let texel = ofHat
                        ? resolved.hatTexel(atX: x, y: y, width: image.width, height: image.height)
                        : resolved.texel(atX: x, y: y, width: image.width, height: image.height),
                      isIncluded(bareTexels.pixel(atX: texel, y: 0), resolvedTexels.pixel(atX: texel, y: 0)),
                      (hud.pixel(atX: x, y: y).w > 0) == underHUD else { continue }
                pixels.append(Pixel(x: x, y: y))
            }
        }
        return pixels
    }

    /// The output pixels where a creature is painted when nothing hides it, whose
    /// class marks `isIncluded` accepts, the ones the HUD covers or the ones it leaves uncovered.
    func figurePixels(underHUD: Bool = false,
                      where isIncluded: (_ bare: UInt8, _ resolved: UInt8) -> Bool = { _, _ in true }) -> [Pixel] {
        let bareMarks = marks(of: bareFigures), resolvedMarks = marks(of: resolvedFigures)
        return bareMarks.indices.filter { index in
            bareMarks[index] > 0 && isIncluded(bareMarks[index], resolvedMarks[index])
                && (hud.pixel(atX: index % image.width, y: index / image.width).w > 0) == underHUD
        }.map { Pixel(x: $0 % image.width, y: $0 / image.width) }
    }

    /// The class mark of the foremost picture at every output pixel, 0 where none is painted.
    private func marks(of figures: CreatureFigureLayer) -> [UInt8] {
        let side = CreatureFigureLayer.pictureSide, scale = image.width / viewport.columns
        var marks = [UInt8](repeating: 0, count: image.width * image.height)
        for (slot, window) in figures.windows.enumerated() {
            let picture = Picture(figures.pixels(slot: slot), width: side)
            for y in 0..<(FigurePicture.rowsOfCells * scale) {
                for x in 0..<(FigurePicture.columnsOfCells * scale) {
                    let outputX = window.column * scale + x, outputY = window.row * scale + y
                    guard (0..<image.width).contains(outputX), (0..<image.height).contains(outputY) else { continue }
                    // The texel under the centre of the output pixel.
                    let mark = picture.pixel(atX: (2 * x + 1) * FigureCanvas.pixelsPerCell / (2 * scale),
                                             y: (2 * y + 1) * FigureCanvas.pixelsPerCell / (2 * scale)).w
                    if mark > 0 { marks[outputY * image.width + outputX] = mark }
                }
            }
        }
        return marks
    }

    /// The output pixels of the grid cell at `index`.
    func pixels(inCell index: Int) -> [Pixel] {
        let scale = image.width / viewport.columns
        let left = index % viewport.columns * scale, top = index / viewport.columns * scale
        return (0..<scale * scale).map { Pixel(x: left + $0 % scale, y: top + $0 / scale) }
    }

    /// Alpha of the graph's layer `index` in the cell under `pixel`.
    func alpha(ofLayer index: Int, at pixel: Pixel) -> UInt8 {
        let scale = image.width / viewport.columns
        return layers[index].pixels[(pixel.y / scale * viewport.columns + pixel.x / scale) * 4 + 3]
    }
}

/// A renderer that draws published frames into an offscreen target.
@MainActor
final class MetalPictureStage {
    /// What the renderer's callbacks write.
    private final class Callbacks {
        var errors: [String] = []
        var drawn: MTLCommandBuffer?
        var updatesModel = true
    }

    /// The view's longer side in scenario playback, in cells.
    private static let scenarioLongEdgeCells = 64

    let model: GameModel
    let renderer: MetalRenderer
    private let view: InputMetalView
    private let target: MTLTexture
    private let callbacks = Callbacks()
    /// The published bundle that supplies every field a test does not set.
    private(set) var base: SnapshotBundle!

    var tick: UInt64 { base.tick }
    /// Whether drawing a frame also advances the model, as in the app.
    var updatesModel: Bool {
        get { callbacks.updatesModel }
        set { callbacks.updatesModel = newValue }
    }

    init(width: Int = 640, height: Int = 400, isStreamed: Bool = false) throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "No Metal device")
        let storage = InMemorySettingsStorage()
        if isStreamed { storage.set("spawn", forKey: "noirpx.settings.debug.streamedRun") }
        let model = GameModel(settingsStorage: storage, startsSimulationThread: false)
        let callbacks = callbacks
        self.model = model
        renderer = MetalRenderer(
            device: device,
            onError: { callbacks.errors.append($0) },
            onViewport: { _ in },
            onRasterizeTime: { _ in },
            onLightMapTime: { _ in },
            onFrameTime: { _ in },
            onUpdate: { if callbacks.updatesModel { model.update(at: $0) } }
        )
        view = InputMetalView(frame: CGRect(x: 0, y: 0, width: width, height: height))
        view.device = device
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        view.autoResizeDrawable = false
        view.drawableSize = CGSize(width: width, height: height)

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width,
                                                                  height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = device.hasUnifiedMemory ? .shared : .managed
        let target = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        self.target = target
        renderer.frameTargetProvider = { _ in
            FrameTarget(texture: target, finish: { commandBuffer in
                if target.storageMode == .managed, let blit = commandBuffer.makeBlitCommandEncoder() {
                    blit.synchronize(resource: target)
                    blit.endEncoding()
                }
                callbacks.drawn = commandBuffer
            })
        }
        renderer.setGameModel(model, seed: 1)
    }

    /// A stage whose drawable holds the shipping view at `WitchRasterizer.pixelsPerCell`
    /// pixels a cell, on both edges: about 16:10 with an even row count.
    static func texelPerPixel(isStreamed: Bool = false) throws -> MetalPictureStage {
        let columns = FixtureViewport.longEdgeCells
        let rows = (columns * 5 / 8) & ~1
        return try MetalPictureStage(width: columns * WitchRasterizer.pixelsPerCell,
                                     height: rows * WitchRasterizer.pixelsPerCell, isStreamed: isStreamed)
    }

    /// Opens a sandbox scenario: its camera is part of the bundle.
    func enterScenario() throws {
        model.handleActionTag(.titleSandbox)
        model.handleActionTag(.sandboxScenario(0))
        model.simulationWorker.pump(steps: 0)
        base = try XCTUnwrap(model.currentBundle)
        XCTAssertNotNil(base.sandbox)
    }

    func startRun(seed: UInt64) throws {
        model.startTitleRun(seed: seed)
        model.simulationWorker.pump(steps: 0)
        model.update(at: 0)
        let deadline = Date(timeIntervalSinceNow: hostTestHangLimit)
        while model.loadingProgress != nil, Date() < deadline {
            model.simulationWorker.pump(steps: 1)
            model.update(at: ProcessInfo.processInfo.systemUptime)
        }
        XCTAssertNil(model.loadingProgress, "the run never left the loading screen")
        base = try XCTUnwrap(model.currentBundle)
    }

    /// `base` at the tick of `frame`, showing `frame` over `snapshot` in a wide
    /// world. `camera` is the scenario's; nil keeps the run's follow camera.
    func bundle(snapshot: SimulationSnapshot, frame: RenderFrame, camera: CellPosition?) -> SnapshotBundle {
        let bundle = base!
        let sandbox = camera.flatMap { camera in
            bundle.sandbox.map {
                SandboxPlaybackState(scenarioId: $0.scenarioId, cameraCenter: camera,
                                     cameraLongEdgeCells: Self.scenarioLongEdgeCells,
                                     completedTicks: $0.completedTicks, durationTicks: $0.durationTicks)
            }
        }
        return SnapshotBundle(
            snapshot: snapshot, character: bundle.character, creatures: bundle.creatures,
            flask: bundle.flask, health: bundle.health, maxHealth: bundle.maxHealth,
            levitationEnergy: bundle.levitationEnergy, runGold: bundle.runGold, runKills: bundle.runKills,
            level: bundle.level, biomeName: bundle.biomeName, sanctuaryState: bundle.sanctuaryState,
            activePerks: bundle.activePerks, activeWand: bundle.activeWand,
            nextWandSlotIndex: bundle.nextWandSlotIndex, secondaryWand: bundle.secondaryWand,
            mana: bundle.mana, maxMana: bundle.maxMana, isCasting: bundle.isCasting,
            isLevelComplete: bundle.isLevelComplete, tick: frame.tick, runStartTick: bundle.runStartTick,
            outcome: bundle.outcome, causeOfDeath: bundle.causeOfDeath,
            worldBounds: FixtureViewport.CellRange(x: -100_000...100_000, y: -100_000...100_000),
            worldSize: bundle.worldSize, worldSpawnY: bundle.worldSpawnY, worldSpawn: bundle.worldSpawn,
            cellsToExit: bundle.cellsToExit, totalSteps: bundle.totalSteps,
            simulatedToWallRatio: bundle.simulatedToWallRatio, seed: bundle.seed,
            runModifiers: bundle.runModifiers, renderFrame: frame, incrementalSnapshot: nil,
            residentChunks: bundle.residentChunks, runGeneration: bundle.runGeneration, sandbox: sandbox,
            playerStatuses: bundle.playerStatuses, inStreamedSanctuary: bundle.inStreamedSanctuary,
            carriedParts: bundle.carriedParts
        )
    }

    /// Draws `bundle`, or the current screen, and waits for the GPU. Returns how long
    /// the renderer's `draw` and the frame's command buffer took, in seconds.
    @discardableResult
    func render(_ bundle: SnapshotBundle?,
                publishedAt: Double = ProcessInfo.processInfo.systemUptime) async throws -> (cpu: Double, gpu: Double) {
        if let bundle { model.simulationWorker.publishForTesting(bundle, publishedAt: publishedAt) }
        callbacks.drawn = nil
        let start = ProcessInfo.processInfo.systemUptime
        renderer.draw(in: view)
        let cpu = ProcessInfo.processInfo.systemUptime - start
        let commandBuffer = try XCTUnwrap(callbacks.drawn, "the frame was not drawn")
        await commandBuffer.completed()
        XCTAssertNil(commandBuffer.error)
        if let bundle { XCTAssertEqual(renderer.atlasSyncForTesting?.tick, bundle.tick) }
        return (cpu, commandBuffer.gpuEndTime - commandBuffer.gpuStartTime)
    }

    /// The pixels the renderer draws for `bundle`, or for the current screen.
    func draw(_ bundle: SnapshotBundle?,
              publishedAt: Double = ProcessInfo.processInfo.systemUptime) async throws -> Picture {
        try await render(bundle, publishedAt: publishedAt)
        var bytes = [UInt8](repeating: 0, count: target.width * target.height * 4)
        bytes.withUnsafeMutableBytes { buffer in
            target.getBytes(buffer.baseAddress!, bytesPerRow: target.width * 4,
                            from: MTLRegionMake2D(0, 0, target.width, target.height), mipmapLevel: 0)
        }
        for offset in stride(from: 0, to: bytes.count, by: 4) { bytes.swapAt(offset, offset + 2) }
        return Picture(bytes, width: target.width)
    }

    /// The CPU picture of `bundle` under the camera the renderer uses for it.
    /// For a run, call it after drawing `bundle`.
    func reference(for bundle: SnapshotBundle, previous: SnapshotBundle? = nil,
                   alpha: Float = 1) throws -> MetalPictureReference {
        let frame = try XCTUnwrap(bundle.renderFrame)
        let follow = bundle.sandbox == nil ? try XCTUnwrap(renderer.followCameraForTesting) : nil
        let center = follow.map {
            CellPosition(x: Int($0.position.x.rounded()), y: Int($0.position.y.rounded()))
        }
        let viewport = try XCTUnwrap(MetalRenderer.worldViewport(
            drawableSize: view.drawableSize, followCenter: center ?? CellPosition(x: 0, y: 0),
            sandbox: bundle.sandbox, worldBounds: bundle.worldBounds))
        // Whole pixels, so that every texel lands where the CPU puts it.
        XCTAssertEqual(viewport.x, 0)
        XCTAssertEqual(viewport.y, 0)
        XCTAssertEqual(Int(viewport.width), target.width)
        XCTAssertEqual(Int(viewport.height), target.height)
        XCTAssertEqual(viewport.scale, viewport.scale.rounded())
        XCTAssertGreaterThanOrEqual(viewport.scale, 4)

        let camera = RenderCamera(
            position: follow?.position ?? SIMD2(Float(viewport.center.x), Float(viewport.center.y)),
            zoom: follow?.zoom ?? 1, columns: viewport.columns, rows: viewport.rows,
            longEdgeCells: max(viewport.columns, viewport.rows))
        let layers = RenderGraph.defaultGraph.execute(frame: frame, viewport: viewport, camera: camera,
                                                      snapshot: bundle.snapshot)
        let image = RenderGraph.image(
            layers, viewport: viewport, frame: frame, camera: camera, snapshot: bundle.snapshot,
            ambient: frame.ambientLevel, width: target.width, height: target.height,
            previousFrame: previous?.renderFrame, interpolationAlpha: alpha)

        var scratch = [UInt8](repeating: 0, count: viewport.columns * viewport.rows * 4)
        let flash = FixturePixels.applyBlastFlash(
            frame.blastFlash, frameTick: frame.tick, to: &scratch, columns: viewport.columns, rows: viewport.rows,
            cameraX: viewport.center.x, cameraY: viewport.center.y)
        let resolved = RenderGraph.witchLayer(
            layers, viewport: viewport, frame: frame, camera: camera, snapshot: bundle.snapshot, flash: flash,
            previousFrame: previous?.renderFrame, interpolationAlpha: alpha)
        var bare = WitchLayer()
        bare.draw(frame.drawnWitch(previous: previous?.renderFrame, alpha: alpha), cameraX: viewport.center.x,
                  cameraY: viewport.center.y, columns: viewport.columns, rows: viewport.rows)

        let resolvedFigures = RenderGraph.figureLayer(
            layers, viewport: viewport, frame: frame, camera: camera, flash: flash,
            previousFrame: previous?.renderFrame, interpolationAlpha: alpha)
        var bareFigures = CreatureFigureLayer()
        bareFigures.draw(frame.drawnCreatures(previous: previous?.renderFrame, alpha: alpha),
                         cameraX: viewport.center.x, cameraY: viewport.center.y,
                         columns: viewport.columns, rows: viewport.rows)

        return MetalPictureReference(viewport: viewport, image: Picture(image, width: target.width), hud: try hud(),
                                     layers: layers, bare: bare, resolved: resolved,
                                     bareFigures: bareFigures, resolvedFigures: resolvedFigures)
    }

    /// The HUD over the whole target, each canvas pixel repeated.
    private func hud() throws -> Picture {
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: target.width, destinationHeight: target.height))
        var gameUI = GameUI.standard(canvas: canvas)
        let overlay = DisplayListRaster.overlay(gameUI.displayList(state: try XCTUnwrap(model.displayState)))
        return Picture(upscaleNearest(overlay, fromWidth: canvas.width, fromHeight: canvas.height,
                                      toWidth: target.width, toHeight: target.height), width: target.width)
    }

    /// The renderer reported one message per entry of `expected`, containing it.
    func assertErrors(_ expected: [String], _ label: String = "") async throws {
        // Error callbacks arrive through the main queue.
        // Timing assertion: no other renderer error within 1 s.
        try await Task.sleep(nanoseconds: 1_000_000_000)
        XCTAssertEqual(callbacks.errors.count, expected.count, "\(label): \(callbacks.errors)")
        for (message, part) in zip(callbacks.errors, expected) {
            XCTAssertTrue(message.contains(part), "\(label): \(message)")
        }
    }
}
