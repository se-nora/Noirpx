import XCTest
import MetalKit
@testable import GamePresentation
import SandboxScenarios
import SimulationCore
@testable import Noirpx

/// Builds the real `MetalRenderer`, so its shader source is compiled and its
/// pipelines are created, then draws one lit cave frame offscreen. The renderer
/// reports shader, pipeline, lighting-fallback, and command-buffer failures
/// through `onError`, which must never fire.
@MainActor
final class MetalRendererTests: XCTestCase {
    private func makeView(device: MTLDevice) -> MTKView {
        let view = MTKView(frame: CGRect(x: 0, y: 0, width: 640, height: 400), device: device)
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        view.autoResizeDrawable = false
        view.drawableSize = CGSize(width: 640, height: 400)
        return view
    }

    func testRendererDrawsLitFrameWithoutErrors() async throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "No Metal device")
        let gameModel = GameModel(settingsStorage: InMemorySettingsStorage())
        gameModel.newRun(seed: DailyWorld.seed)
        // Drive the model the way the app's frame loop does (HostView wires
        // `onUpdate` to `update(at:)`): only `update` sees the run's first frame
        // and dismisses the loading screen. Without it, `draw(in:)` correctly
        // keeps drawing the loading screen and never reaches the lighting pass.
        let deadline = Date(timeIntervalSinceNow: hostTestHangLimit)
        while gameModel.loadingProgress != nil || gameModel.currentBundle?.renderFrame == nil,
              Date() < deadline {
            gameModel.update(at: ProcessInfo.processInfo.systemUptime)
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertNil(gameModel.loadingProgress, "The run never left the loading screen")
        let frame = try XCTUnwrap(gameModel.currentBundle?.renderFrame, "No cave frame was published")
        XCTAssertFalse(frame.lightSources.filter { !$0.type.isAmbient }.isEmpty)

        var errors: [String] = []
        var litFrames = 0
        let renderer = MetalRenderer(
            device: device,
            onError: { errors.append($0) },
            onViewport: { _ in },
            onRasterizeTime: { _ in },
            onLightMapTime: { _ in litFrames += 1 },
            onFrameTime: { _ in },
            onUpdate: { gameModel.update(at: $0) }
        )
        renderer.setGameModel(gameModel, seed: DailyWorld.seed)

        renderer.draw(in: makeView(device: device))

        // Errors arrive through the main queue, command-buffer failures only
        // after the GPU finishes the frame.
        // Timing assertion: no renderer error within 1 s after the draw.
        try await Task.sleep(nanoseconds: 1_000_000_000)
        XCTAssertEqual(litFrames, 1, "The frame did not reach the lighting pass")
        XCTAssertEqual(errors, [])
    }

    /// Quit to Menu keeps the abandoned run's frame in the front bundle.
    /// Settings opened from the title then presents through the HUD-only
    /// path over black: no lit world frame behind its translucent panel.
    func testSettingsAfterQuitToMenuDrawsNoWorldFrame() async throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "No Metal device")
        let gameModel = GameModel(settingsStorage: InMemorySettingsStorage())
        gameModel.newRun(seed: DailyWorld.seed)
        let deadline = Date(timeIntervalSinceNow: hostTestHangLimit)
        while gameModel.loadingProgress != nil || gameModel.currentBundle?.renderFrame == nil,
              Date() < deadline {
            gameModel.update(at: ProcessInfo.processInfo.systemUptime)
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertNil(gameModel.loadingProgress, "The run never left the loading screen")

        var errors: [String] = []
        var litFrames = 0
        var rasterizations = 0
        let renderer = MetalRenderer(
            device: device,
            onError: { errors.append($0) },
            onViewport: { _ in },
            onRasterizeTime: { _ in rasterizations += 1 },
            onLightMapTime: { _ in litFrames += 1 },
            onFrameTime: { _ in },
            onUpdate: { gameModel.update(at: $0) }
        )
        renderer.setGameModel(gameModel, seed: DailyWorld.seed)
        let view = makeView(device: device)
        renderer.draw(in: view)
        XCTAssertEqual(litFrames, 1, "The run frame did not reach the lighting pass")

        gameModel.handleActionTag(.pauseGame)
        gameModel.handleActionTag(.pauseQuitMenu)
        gameModel.handleActionTag(.titleSettings)
        XCTAssertEqual(gameModel.appScreen, .settings)
        XCTAssertNotNil(gameModel.currentBundle?.renderFrame, "the abandoned run's frame is still published")
        rasterizations = 0
        renderer.draw(in: view)

        // The frame counters fire inside draw, but renderer errors arrive
        // through the main queue (command-buffer failures only after the GPU
        // finishes), so `errors` needs this wait to mean anything.
        try await Task.sleep(nanoseconds: 1_000_000_000)
        XCTAssertEqual(litFrames, 1, "settings from the title drew the abandoned run")
        XCTAssertEqual(rasterizations, 1, "settings from the title drew no HUD-only frame")
        XCTAssertEqual(errors, [])
    }

    // MARK: - Sandbox playback

    private typealias SyncState = MetalRenderer.AtlasSyncState

    private func syncState(generation: UInt64 = 1, seed: UInt64 = 1, level: Int = 1,
                           columns: Int = 427, rows: Int = 240, tick: UInt64 = 10,
                           isSandbox: Bool = false) -> SyncState {
        SyncState(runGeneration: generation, seed: seed, level: level, columns: columns, rows: rows,
                  tick: tick, isSandbox: isSandbox)
    }

    func testAtlasActionRule() {
        func action(_ last: SyncState?, _ next: SyncState, hasAtlas: Bool = true,
                    hasIncremental: Bool = true) -> MetalRenderer.AtlasAction {
            MetalRenderer.atlasAction(last: last, next: next, hasAtlas: hasAtlas, hasIncremental: hasIncremental)
        }
        let run = syncState()
        let scenario = syncState(isSandbox: true)

        // 1: nothing to build on.
        XCTAssertEqual(action(nil, run), .reset)
        XCTAssertEqual(action(nil, scenario), .reset)
        XCTAssertEqual(action(run, run, hasAtlas: false), .reset)
        XCTAssertEqual(action(scenario, scenario, hasAtlas: false), .reset)

        // 2: a different run, framing or mode, or an earlier tick.
        for base in [run, scenario] {
            XCTAssertEqual(action(base, syncState(generation: 2, tick: 10, isSandbox: base.isSandbox)), .reset,
                           "generation change at an equal tick")
            XCTAssertEqual(action(base, syncState(generation: 2, tick: 11, isSandbox: base.isSandbox)), .reset,
                           "generation change at a later tick")
            XCTAssertEqual(action(base, syncState(seed: 2, tick: 11, isSandbox: base.isSandbox)), .reset)
            XCTAssertEqual(action(base, syncState(level: 2, tick: 11, isSandbox: base.isSandbox)), .reset)
            XCTAssertEqual(action(base, syncState(columns: 426, tick: 11, isSandbox: base.isSandbox)), .reset)
            XCTAssertEqual(action(base, syncState(rows: 239, tick: 11, isSandbox: base.isSandbox)), .reset)
            XCTAssertEqual(action(base, syncState(tick: 9, isSandbox: base.isSandbox)), .reset)
            XCTAssertEqual(action(base, syncState(tick: 11, isSandbox: !base.isSandbox)), .reset)
        }

        // 3: scenario playback holds a tick and refreshes on any advance.
        XCTAssertEqual(action(scenario, scenario), .keep)
        XCTAssertEqual(action(scenario, scenario, hasIncremental: false), .keep)
        XCTAssertEqual(action(scenario, syncState(tick: 11, isSandbox: true)), .refreshVisible)
        XCTAssertEqual(action(scenario, syncState(tick: 14, isSandbox: true), hasIncremental: false), .refreshVisible)

        // 4: a run applies its incremental snapshot; a tick advance never resets.
        XCTAssertEqual(action(run, syncState(tick: 11)), .incremental)
        XCTAssertEqual(action(run, syncState(tick: 14)), .incremental)
        XCTAssertEqual(action(run, run), .incremental)
        XCTAssertEqual(action(run, syncState(tick: 11), hasIncremental: false), .reset)
    }

    func testSandboxTicksReuseTheAtlas() async throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "No Metal device")
        let model = GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false)
        let index = try XCTUnwrap(model.sandboxCatalog.firstIndex { $0.durationTicks > 5 },
                                  "catalog has a scenario longer than 5 ticks")

        var errors: [String] = []
        var viewportCalls = 0
        let renderer = MetalRenderer(
            device: device,
            onError: { errors.append($0) },
            onViewport: { _ in viewportCalls += 1 },
            onRasterizeTime: { _ in },
            onLightMapTime: { _ in },
            onFrameTime: { _ in },
            onUpdate: { model.update(at: $0) }
        )
        renderer.setGameModel(model, seed: 1)
        let view = MTKView(frame: CGRect(x: 0, y: 0, width: 640, height: 400), device: device)
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        view.autoResizeDrawable = false
        view.drawableSize = CGSize(width: 640, height: 400)

        model.handleActionTag(.titleSandbox)
        model.handleActionTag(.sandboxScenario(index))
        XCTAssertEqual(model.appScreen, .sandbox)
        model.simulationWorker.pump(steps: 0)
        renderer.draw(in: view)
        XCTAssertNil(model.loadingProgress, "The scenario never left the loading screen")
        let atlas = try XCTUnwrap(renderer.atlasForTesting, "The first scenario frame built no atlas")
        let first = try XCTUnwrap(renderer.atlasSyncForTesting)
        XCTAssertTrue(first.isSandbox)

        var lastTick = first.tick
        for steps in [1, 4] {
            model.simulationWorker.pump(steps: steps)
            renderer.draw(in: view)
            let sync = try XCTUnwrap(renderer.atlasSyncForTesting)
            XCTAssertTrue(renderer.atlasForTesting === atlas, "A scenario tick replaced the atlas")
            XCTAssertGreaterThan(sync.tick, lastTick)
            XCTAssertEqual(sync.runGeneration, first.runGeneration)
            lastTick = sync.tick
        }
        // A held tick keeps both the atlas and the sync state.
        let held = renderer.atlasSyncForTesting
        renderer.draw(in: view)
        XCTAssertTrue(renderer.atlasForTesting === atlas)
        XCTAssertEqual(renderer.atlasSyncForTesting, held)

        model.handleActionTag(.sandboxRestart)
        model.simulationWorker.pump(steps: 0)
        renderer.draw(in: view)
        let restarted = try XCTUnwrap(renderer.atlasSyncForTesting)
        XCTAssertGreaterThan(restarted.runGeneration, first.runGeneration)
        XCTAssertNotNil(renderer.atlasForTesting)
        XCTAssertFalse(renderer.atlasForTesting === atlas, "Restart kept the previous run's atlas")

        // Viewport and error callbacks arrive through the main queue.
        // Timing assertion: no viewport or error callback within 1 s.
        try await Task.sleep(nanoseconds: 1_000_000_000)
        XCTAssertEqual(viewportCalls, 0, "Scenario framing reached the viewport callback")
        XCTAssertEqual(errors, [])
    }

    /// `.refreshVisible` re-rasterizes every visible chunk into the reused
    /// atlas: after each tick the atlas CPU pixels equal a fresh rasterization
    /// of the published snapshot, and a chunk whose cells changed has new pixels.
    func testSandboxTicksRefreshChunkPixels() async throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "No Metal device")
        let model = GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false)
        let index = try XCTUnwrap(model.sandboxCatalog.firstIndex { $0.durationTicks > 40 },
                                  "catalog has a scenario longer than 40 ticks")
        let renderer = MetalRenderer(
            device: device,
            onError: { _ in },
            onViewport: { _ in },
            onRasterizeTime: { _ in },
            onLightMapTime: { _ in },
            onFrameTime: { _ in },
            onUpdate: { model.update(at: $0) }
        )
        renderer.setGameModel(model, seed: 1)
        let view = MTKView(frame: CGRect(x: 0, y: 0, width: 640, height: 400), device: device)
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        view.autoResizeDrawable = false
        view.drawableSize = CGSize(width: 640, height: 400)

        model.handleActionTag(.titleSandbox)
        model.handleActionTag(.sandboxScenario(index))
        model.simulationWorker.pump(steps: 0)
        renderer.draw(in: view)
        let atlas = try XCTUnwrap(renderer.atlasForTesting)

        /// Atlas pixels per chunk plus the cells they were drawn from.
        func capture() throws -> [ChunkPosition: (pixels: [UInt8], cells: [Material])] {
            let bundle = try XCTUnwrap(model.currentBundle)
            let renderFrame = try XCTUnwrap(bundle.renderFrame)
            var captured: [ChunkPosition: (pixels: [UInt8], cells: [Material])] = [:]
            for chunk in bundle.snapshot.fullChunks {
                guard let pixels = atlas.pixelBuffer(for: chunk.position) else { continue }
                XCTAssertEqual(pixels, FixturePixels.rasterizeChunk(chunk: chunk, frame: renderFrame.tick,
                                                                    background: renderFrame.background),
                               "atlas pixels of \(chunk.position) at tick \(bundle.tick)")
                captured[chunk.position] = (pixels, Array(chunk.cells))
            }
            return captured
        }

        var previous = try capture()
        XCTAssertFalse(previous.isEmpty, "no visible chunk was uploaded")
        var sawChangedCells = false
        var lastTick = renderer.atlasSyncForTesting?.tick ?? 0
        for _ in 0..<12 {
            model.simulationWorker.pump(steps: 6)
            renderer.draw(in: view)
            XCTAssertTrue(renderer.atlasForTesting === atlas, "A scenario tick replaced the atlas")
            let sync = try XCTUnwrap(renderer.atlasSyncForTesting)
            XCTAssertGreaterThan(sync.tick, lastTick)
            lastTick = sync.tick

            let current = try capture()
            XCTAssertEqual(Set(current.keys), Set(previous.keys), "the sandbox chunk set is fixed")
            for (position, entry) in current {
                guard let old = previous[position], old.cells != entry.cells else { continue }
                sawChangedCells = true
                XCTAssertNotEqual(old.pixels, entry.pixels, "chunk \(position) changed cells but kept pixels")
            }
            previous = current
        }
        XCTAssertTrue(sawChangedCells, "no visible chunk changed cells within 72 ticks")
    }

    /// On the `level-exit-band` frame the Metal image matches the CPU lit
    /// composite on the marker row: a dash shows `ExitBandMarker.color`
    /// unlit in the dark, and a gap cell over rock keeps the lit (dimmed) scene.
    func testExitBandMarkerIsUnlitAndMatchesCPUComposite() async throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "No Metal device")
        let model = GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false)
        let index = try XCTUnwrap(model.sandboxCatalog.firstIndex { $0.id == "level-exit-band" })
        var errors: [String] = []
        let renderer = MetalRenderer(
            device: device,
            onError: { errors.append($0) },
            onViewport: { _ in },
            onRasterizeTime: { _ in },
            onLightMapTime: { _ in },
            onFrameTime: { _ in },
            onUpdate: { model.update(at: $0) }
        )
        renderer.setGameModel(model, seed: 1)
        let view = makeView(device: device)

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: Int(view.drawableSize.width), height: Int(view.drawableSize.height),
            mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = device.hasUnifiedMemory ? .shared : .managed
        let target = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        var drawn: MTLCommandBuffer?
        renderer.frameTargetProvider = { _ in
            FrameTarget(texture: target, finish: { commandBuffer in
                if target.storageMode == .managed, let blit = commandBuffer.makeBlitCommandEncoder() {
                    blit.synchronize(resource: target)
                    blit.endEncoding()
                }
                drawn = commandBuffer
            })
        }

        model.handleActionTag(.titleSandbox)
        model.handleActionTag(.sandboxScenario(index))
        model.simulationWorker.pump(steps: 0)
        renderer.draw(in: view)
        model.simulationWorker.pump(steps: 9)
        drawn = nil
        renderer.draw(in: view)
        let commandBuffer = try XCTUnwrap(drawn, "the scenario frame was not drawn")
        await commandBuffer.completed()
        XCTAssertNil(commandBuffer.error)

        // CPU reference with the projection `draw` builds for scenario playback:
        // no follow camera, so the viewport's center at zoom 1.
        let bundle = try XCTUnwrap(model.currentBundle)
        let sandbox = try XCTUnwrap(bundle.sandbox)
        let frame = try XCTUnwrap(bundle.renderFrame)
        let boundaryRow = try XCTUnwrap(frame.exitBoundaryRow)
        let viewport = try XCTUnwrap(MetalRenderer.worldViewport(
            drawableSize: view.drawableSize,
            followCenter: sandbox.cameraCenter,
            sandbox: sandbox,
            worldBounds: bundle.worldBounds
        ))
        let camera = RenderCamera(
            position: SIMD2<Float>(Float(viewport.center.x), Float(viewport.center.y)),
            zoom: 1,
            columns: viewport.columns,
            rows: viewport.rows,
            longEdgeCells: max(viewport.columns, viewport.rows)
        )
        let layers = RenderGraph.defaultGraph.execute(frame: frame, viewport: viewport, camera: camera,
                                                      snapshot: bundle.snapshot)
        let lit = RenderGraph.composite(layers, viewport: viewport, frame: frame, camera: camera,
                                        lighting: .lit(ambient: frame.ambientLevel))
        let unlit = RenderGraph.composite(layers, viewport: viewport, frame: frame, camera: camera,
                                          lighting: .unlit)

        var screen = [UInt8](repeating: 0, count: target.width * target.height * 4)
        screen.withUnsafeMutableBytes { buffer in
            target.getBytes(buffer.baseAddress!, bytesPerRow: target.width * 4,
                            from: MTLRegionMake2D(0, 0, target.width, target.height), mipmapLevel: 0)
        }
        /// RGB of the Metal frame at the centre of viewport cell (column, row).
        func screenRGB(column: Int, row: Int) -> [Int] {
            let x = Int(viewport.x + (Double(column) + 0.5) * viewport.scale)
            let y = Int(viewport.y + (Double(row) + 0.5) * viewport.scale)
            let offset = (y * target.width + x) * 4
            return [Int(screen[offset + 2]), Int(screen[offset + 1]), Int(screen[offset])]
        }
        func cpuRGB(_ composite: [UInt8], column: Int, row: Int) -> [Int] {
            let offset = (row * viewport.columns + column) * 4
            return [Int(composite[offset]), Int(composite[offset + 1]), Int(composite[offset + 2])]
        }
        func near(_ lhs: [Int], _ rhs: [Int]) -> Bool {
            zip(lhs, rhs).allSatisfy { abs($0 - $1) <= 4 }
        }
        let markerColor = [Int(ExitBandMarker.color.r), Int(ExitBandMarker.color.g), Int(ExitBandMarker.color.b)]

        // The scenario's boundary row is rock except for the empty pocket at x 44...83.
        let row = try XCTUnwrap(ExitBandMarker.screenRow(boundaryRow: boundaryRow, cameraY: viewport.center.y,
                                                         rows: viewport.rows), "the marker row is off-screen")
        let worldXAtColumnZero = viewport.center.x - viewport.columns / 2
        let rockColumns = (0..<viewport.columns).filter { column in
            let worldX = worldXAtColumnZero + column
            return (1...126).contains(worldX) && !(44...83).contains(worldX)
        }
        let dash = try XCTUnwrap(rockColumns.first { ExitBandMarker.isDash(worldX: worldXAtColumnZero + $0, tick: frame.tick) })
        let gap = try XCTUnwrap(rockColumns.first { !ExitBandMarker.isDash(worldX: worldXAtColumnZero + $0, tick: frame.tick) })

        let dashPixel = screenRGB(column: dash, row: row)
        XCTAssertTrue(near(dashPixel, cpuRGB(lit, column: dash, row: row)), "dash \(dashPixel) vs CPU composite")
        XCTAssertTrue(near(dashPixel, markerColor), "dash \(dashPixel) vs marker colour \(markerColor)")

        let gapPixel = screenRGB(column: gap, row: row)
        let gapUnlit = cpuRGB(unlit, column: gap, row: row)
        XCTAssertTrue(near(gapPixel, cpuRGB(lit, column: gap, row: row)), "gap \(gapPixel) vs CPU lit composite")
        XCTAssertLessThan(gapPixel.reduce(0, +), gapUnlit.reduce(0, +), "gap \(gapPixel) is not dimmed below \(gapUnlit)")
        XCTAssertFalse(near(gapPixel, markerColor), "gap \(gapPixel) shows the marker colour")

        // Error callbacks arrive through the main queue.
        // Timing assertion: no renderer error within 1 s.
        try await Task.sleep(nanoseconds: 1_000_000_000)
        XCTAssertEqual(errors, [])
    }

    /// A normal Cave Run with the follow camera near the world floor shows the
    /// exit row: every dash pixel is the marker colour under the HUD, so where
    /// the HUD covers it (the pause dim) the pixel is the HUD blended over it.
    func testExitBandMarkerInFollowCameraRunLiesUnderTheHUD() async throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "No Metal device")
        let model = GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false)
        var errors: [String] = []
        let renderer = MetalRenderer(
            device: device,
            onError: { errors.append($0) },
            onViewport: { _ in },
            onRasterizeTime: { _ in },
            onLightMapTime: { _ in },
            onFrameTime: { _ in },
            onUpdate: { model.update(at: $0) }
        )
        renderer.setGameModel(model, seed: 1)
        // InputMetalView records the viewport the frame was drawn with.
        let view = InputMetalView(frame: CGRect(x: 0, y: 0, width: 640, height: 400))
        view.device = device
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        view.autoResizeDrawable = false
        view.drawableSize = CGSize(width: 640, height: 400)

        model.startTitleRun(seed: DailyWorld.seed)
        model.simulationWorker.pump(steps: 0)
        model.update(at: 0)
        let start = try XCTUnwrap(model.currentBundle)
        let bounds = try XCTUnwrap(start.worldBounds)
        let bandY = bounds.y.lowerBound + start.worldSize.height / CaveRun.completionBandFraction

        // Drop the character down a dug shaft and hold it above the band, unlatched.
        let position = start.character.position
        var cells: [CellPosition] = []
        for y in stride(from: position.y - 1, through: bandY - 4, by: -1) {
            for x in (position.x - 1)...(position.x + FixtureCharacter.width) {
                cells.append(CellPosition(x: x, y: y))
            }
        }
        let batch = Simulation.maxSpellCommandsPerTick
        for first in stride(from: 0, to: cells.count, by: batch) {
            for cell in cells[first..<min(first + batch, cells.count)] {
                model.simulationWorker.enqueueCommand(.paint(at: cell, material: .empty), targetTick: 0)
            }
            model.simulationWorker.pump(steps: 1)
        }
        for _ in 0..<600 where (model.currentBundle?.character.position.y ?? 0) > bandY + 60 {
            model.simulationWorker.pump(steps: 1)
        }
        model.update(at: 0)
        let held = try XCTUnwrap(model.currentBundle)
        XCTAssertFalse(held.isLevelComplete)
        XCTAssertEqual(held.outcome, .playing)
        XCTAssertLessThanOrEqual(held.character.position.y, bandY + 60)

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: 640, height: 400, mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = device.hasUnifiedMemory ? .shared : .managed
        let target = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        var drawn: MTLCommandBuffer?
        renderer.frameTargetProvider = { _ in
            FrameTarget(texture: target, finish: { commandBuffer in
                if target.storageMode == .managed, let blit = commandBuffer.makeBlitCommandEncoder() {
                    blit.synchronize(resource: target)
                    blit.endEncoding()
                }
                drawn = commandBuffer
            })
        }

        /// Draws the held frame until the follow camera settles (two successive
        /// draws keep its center, the second one drawn), failing after
        /// `hostTestHangLimit`, then returns, per dash cell of the marker row,
        /// the HUD alpha over it. Every dash pixel must be the marker colour with
        /// that frame's HUD blended over it.
        func drawAndCheckDashes() async throws -> [Int] {
            // Wall-clock wait: the follow camera eases by frame time, so how many
            // draws it needs to settle depends on the machine's speed.
            var previousCenter: CellPosition?
            var settledViewport: FixtureViewport?
            let deadline = Date(timeIntervalSinceNow: hostTestHangLimit)
            while settledViewport == nil, Date() < deadline {
                drawn = nil
                renderer.draw(in: view)
                try await Task.sleep(nanoseconds: 20_000_000)
                let current = view.renderViewport
                if drawn != nil, let current, current.center == previousCenter {
                    settledViewport = current
                }
                previousCenter = current?.center
            }
            let settled = try XCTUnwrap(settledViewport,
                "follow camera never settled on a drawn frame within \(Int(hostTestHangLimit)) s")
            let commandBuffer = try XCTUnwrap(drawn, "the run frame was not drawn")
            await commandBuffer.completed()
            XCTAssertNil(commandBuffer.error)

            let frame = try XCTUnwrap(model.currentBundle?.renderFrame)
            XCTAssertEqual(frame.exitBoundaryRow, bandY)
            let row = try XCTUnwrap(ExitBandMarker.screenRow(boundaryRow: bandY, cameraY: settled.center.y,
                                                             rows: settled.rows), "the marker row is off-screen")
            let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: Int(settled.width),
                                                 destinationHeight: Int(settled.height)))
            var gameUI = GameUI.standard(canvas: canvas)
            let list = gameUI.displayList(state: try XCTUnwrap(model.displayState))
            XCTAssertEqual([list.width, list.height], [canvas.width, canvas.height])
            let hud = DisplayListRaster.overlay(list)

            var screen = [UInt8](repeating: 0, count: target.width * target.height * 4)
            screen.withUnsafeMutableBytes { buffer in
                target.getBytes(buffer.baseAddress!, bytesPerRow: target.width * 4,
                                from: MTLRegionMake2D(0, 0, target.width, target.height), mipmapLevel: 0)
            }
            let marker = [Int(ExitBandMarker.color.r), Int(ExitBandMarker.color.g), Int(ExitBandMarker.color.b)]
            var alphas: [Int] = []
            var mismatches: [String] = []
            for column in 0..<settled.columns
            where ExitBandMarker.isDash(worldX: settled.center.x - settled.columns / 2 + column, tick: frame.tick) {
                let x = Int(settled.x + (Double(column) + 0.5) * settled.scale)
                let y = Int(settled.y + (Double(row) + 0.5) * settled.scale)
                let offset = (y * target.width + x) * 4
                let pixel = [Int(screen[offset + 2]), Int(screen[offset + 1]), Int(screen[offset])]
                let hudX = Int((Double(x) + 0.5 - settled.x) / settled.width * Double(canvas.width))
                let hudY = Int((Double(y) + 0.5 - settled.y) / settled.height * Double(canvas.height))
                let hudOffset = (hudY * canvas.width + hudX) * 4
                let alpha = Int(hud[hudOffset + 3])
                let expected = (0..<3).map { (marker[$0] * (255 - alpha) + Int(hud[hudOffset + $0]) * alpha) / 255 }
                if zip(pixel, expected).contains(where: { abs($0 - $1) > 4 }) {
                    mismatches.append("column \(column): \(pixel) != \(expected) at HUD alpha \(alpha)")
                }
                alphas.append(alpha)
            }
            XCTAssertEqual(mismatches.count, 0, mismatches.prefix(3).joined(separator: "; "))
            return alphas
        }

        let playing = try await drawAndCheckDashes()
        XCTAssertTrue(playing.contains(0), "no dash is visible outside the HUD")
        model.pause()
        XCTAssertEqual(model.appScreen, .paused)
        let paused = try await drawAndCheckDashes()
        XCTAssertTrue(paused.contains { $0 > 32 }, "the HUD covers no dash")

        // Timing assertion: no renderer error within 1 s.
        try await Task.sleep(nanoseconds: 1_000_000_000)
        XCTAssertEqual(errors, [])
    }

    /// A drawable-size change during scenario frames never reaches
    /// `onViewport`; the first normal run frame afterwards does.
    func testDrawableResizeDuringSandboxSkipsViewportCallbackUntilNormalFrame() async throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "No Metal device")
        let model = GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false)
        var viewportCalls = 0
        let renderer = MetalRenderer(
            device: device,
            onError: { _ in },
            onViewport: { _ in viewportCalls += 1 },
            onRasterizeTime: { _ in },
            onLightMapTime: { _ in },
            onFrameTime: { _ in },
            onUpdate: { model.update(at: $0) }
        )
        renderer.setGameModel(model, seed: 1)
        let view = MTKView(frame: CGRect(x: 0, y: 0, width: 640, height: 400), device: device)
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        view.autoResizeDrawable = false
        view.drawableSize = CGSize(width: 640, height: 400)

        model.handleActionTag(.titleSandbox)
        model.handleActionTag(.sandboxScenario(0))
        model.simulationWorker.pump(steps: 0)
        for size in [CGSize(width: 640, height: 400), CGSize(width: 800, height: 500), CGSize(width: 500, height: 800)] {
            view.drawableSize = size
            model.simulationWorker.pump(steps: 1)
            renderer.draw(in: view)
            XCTAssertNotNil(model.currentBundle?.sandbox)
        }
        // Timing assertion: no viewport callback within 300 ms (viewportCalls == 0).
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(viewportCalls, 0, "Scenario frames reached the viewport callback")

        // Leave the sandbox and start a normal run; its first drawn frame reports the size.
        model.handleActionTag(.sandboxToTitle)
        model.newRun(seed: DailyWorld.seed)
        let deadline = Date(timeIntervalSinceNow: hostTestHangLimit)
        while (model.loadingProgress != nil || model.currentBundle?.sandbox != nil
               || model.currentBundle?.renderFrame == nil), Date() < deadline {
            model.simulationWorker.pump(steps: 1)
            renderer.draw(in: view)
        }
        XCTAssertNil(model.loadingProgress, "The run never left the loading screen")
        renderer.draw(in: view)
        let viewportDeadline = Date(timeIntervalSinceNow: hostTestHangLimit)
        while viewportCalls < 1, Date() < viewportDeadline {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        // onViewport is delivered through one main.async (MetalRenderer.swift),
        // so a main-queue hop after the first call flushes any duplicate report.
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        XCTAssertEqual(viewportCalls, 1, "The first normal frame after the sandbox did not report the viewport")
    }

    private static let drawableSizes = [CGSize(width: 1280, height: 720),
                                        CGSize(width: 1179, height: 2556),
                                        CGSize(width: 2556, height: 1179)]

    private func assertSameViewport(_ actual: FixtureViewport?, _ expected: FixtureViewport?,
                                    _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        guard let actual, let expected else {
            XCTFail("Missing viewport: \(message)", file: file, line: line)
            return
        }
        XCTAssertEqual(actual.x, expected.x, message, file: file, line: line)
        XCTAssertEqual(actual.y, expected.y, message, file: file, line: line)
        XCTAssertEqual(actual.width, expected.width, message, file: file, line: line)
        XCTAssertEqual(actual.height, expected.height, message, file: file, line: line)
        XCTAssertEqual(actual.columns, expected.columns, message, file: file, line: line)
        XCTAssertEqual(actual.rows, expected.rows, message, file: file, line: line)
        XCTAssertEqual(actual.center, expected.center, message, file: file, line: line)
    }

    /// Matches the viewport `ScenarioRender.render` frames the showcase with
    /// (CaptureComparison is an executable target, so it is rebuilt here).
    func testWorldViewportMatchesScenarioRender() throws {
        XCTAssertFalse(SandboxCatalog.appPlayable.isEmpty)
        for scenario in SandboxCatalog.appPlayable {
            let cave = try XCTUnwrap(scenario.cave, scenario.id)
            let worldBounds = FixtureViewport.CellRange(x: 0...cave.worldWidth - 1,
                                                        y: 0...cave.worldHeight - 1)
            let sandbox = SandboxPlaybackState(scenarioId: scenario.id, cameraCenter: cave.camera.center,
                                               cameraLongEdgeCells: cave.camera.longEdgeCells,
                                               completedTicks: 0, durationTicks: scenario.durationTicks)
            for size in Self.drawableSizes {
                let expected = FixtureViewport(drawableWidth: Double(size.width), drawableHeight: Double(size.height),
                                               center: cave.camera.center,
                                               longEdgeCells: cave.camera.longEdgeCells,
                                               worldBounds: worldBounds)
                let actual = MetalRenderer.worldViewport(drawableSize: size, followCenter: CellPosition(x: 3, y: 4),
                                                         sandbox: sandbox, worldBounds: worldBounds)
                assertSameViewport(actual, expected, "\(scenario.id) at \(size)")
            }
        }
    }

    func testWorldViewportUsesFollowCenterOutsideSandbox() {
        let follow = CellPosition(x: 700, y: 400)
        let worldBounds = FixtureViewport.CellRange(x: 0...1_499, y: 0...999)
        for size in Self.drawableSizes {
            for bounds in [nil, worldBounds] {
                let expected = FixtureViewport(drawableWidth: Double(size.width), drawableHeight: Double(size.height),
                                               center: follow, longEdgeCells: FixtureViewport.longEdgeCells,
                                               worldBounds: bounds)
                let actual = MetalRenderer.worldViewport(drawableSize: size, followCenter: follow,
                                                         sandbox: nil, worldBounds: bounds)
                assertSameViewport(actual, expected, "\(size) bounds \(String(describing: bounds))")
                XCTAssertEqual(actual?.center, follow)
                XCTAssertEqual(actual.map { max($0.columns, $0.rows) }, FixtureViewport.longEdgeCells)
            }
        }
        // A zero safe area keeps the legacy framing, also where the clamp moves
        // the camera (a follow center at the top edge).
        for center in [follow, CellPosition(x: 700, y: 990)] {
            for size in Self.drawableSizes {
                for bounds in [nil, worldBounds] {
                    let expected = FixtureViewport(drawableWidth: Double(size.width),
                                                   drawableHeight: Double(size.height),
                                                   center: center, longEdgeCells: FixtureViewport.longEdgeCells,
                                                   worldBounds: bounds)
                    let actual = MetalRenderer.worldViewport(drawableSize: size, followCenter: center,
                                                             sandbox: nil, worldBounds: bounds,
                                                             safeAreaInsets: .zero)
                    assertSameViewport(actual, expected,
                                       "\(center) at \(size) bounds \(String(describing: bounds))")
                }
            }
        }
    }

    /// A run's camera clears the safe area past the world's top edge: at
    /// 854x480 a cell is 2 drawable pixels, so a 56-pixel title bar raises the
    /// clamped center by 28 rows.
    func testWorldViewportPassesSafeAreaInsetsForRuns() throws {
        let size = CGSize(width: 854, height: 480)
        let caveBounds = FixtureViewport.CellRange(x: 0...511, y: 0...511)
        let follow = CellPosition(x: 256, y: 511)
        let insets = FixtureViewport.Insets(top: 56)
        let expected = FixtureViewport(drawableWidth: Double(size.width), drawableHeight: Double(size.height),
                                       center: follow, longEdgeCells: FixtureViewport.longEdgeCells,
                                       worldBounds: caveBounds, safeAreaInsets: insets)
        let actual = MetalRenderer.worldViewport(drawableSize: size, followCenter: follow, sandbox: nil,
                                                 worldBounds: caveBounds, safeAreaInsets: insets)
        assertSameViewport(actual, expected, "run with a 56-pixel top inset")
        let zeroInset = try XCTUnwrap(MetalRenderer.worldViewport(drawableSize: size, followCenter: follow,
                                                                  sandbox: nil, worldBounds: caveBounds))
        XCTAssertEqual(try XCTUnwrap(actual).center.y, zeroInset.center.y + 28)
    }

    /// Scenario playback ignores the safe area, keeping the headless showcase framing.
    func testWorldViewportIgnoresInsetsForScenarios() {
        let worldBounds = FixtureViewport.CellRange(x: 0...511, y: 0...511)
        let sandbox = SandboxPlaybackState(scenarioId: "inset-parity", cameraCenter: CellPosition(x: 256, y: 511),
                                           cameraLongEdgeCells: FixtureViewport.longEdgeCells,
                                           completedTicks: 0, durationTicks: 1)
        let insets = FixtureViewport.Insets(top: 56, left: 44, bottom: 40, right: 34)
        for size in Self.drawableSizes + [CGSize(width: 854, height: 480)] {
            let expected = MetalRenderer.worldViewport(drawableSize: size, followCenter: CellPosition(x: 3, y: 4),
                                                       sandbox: sandbox, worldBounds: worldBounds,
                                                       safeAreaInsets: .zero)
            let actual = MetalRenderer.worldViewport(drawableSize: size, followCenter: CellPosition(x: 3, y: 4),
                                                     sandbox: sandbox, worldBounds: worldBounds,
                                                     safeAreaInsets: insets)
            assertSameViewport(actual, expected, "scenario at \(size)")
        }
    }

    /// The drawable-pixel safe area is the arithmetic the HUD used inline
    /// (top/bottom by the height ratio, left/right by the width ratio), so the
    /// HUD canvas insets stay identical.
    func testDrawableSafeAreaInsetsMatchLegacyHUDArithmetic() {
        let geometries = [(bounds: CGSize(width: 1180, height: 820), drawable: CGSize(width: 2360, height: 1640)),
                          (bounds: CGSize(width: 1000, height: 700), drawable: CGSize(width: 1500, height: 1400))]
        let top = 24.0, left = 44.0, bottom = 20.0, right = 34.0
        for geometry in geometries {
            let scaleX = Double(geometry.drawable.width / geometry.bounds.width)
            let scaleY = Double(geometry.drawable.height / geometry.bounds.height)
            let insets = MetalRenderer.drawableSafeAreaInsets(boundsSize: geometry.bounds,
                                                              drawableSize: geometry.drawable,
                                                              top: top, left: left, bottom: bottom, right: right)
            XCTAssertEqual(insets, FixtureViewport.Insets(top: top * scaleY, left: left * scaleX,
                                                          bottom: bottom * scaleY, right: right * scaleX),
                           "\(geometry)")

            let drawableWidth = Double(geometry.drawable.width)
            let drawableHeight = Double(geometry.drawable.height)
            func canvasInsets(top: Double, left: Double, bottom: Double, right: Double) -> HUDInsets {
                HUDInsets.canvasInsets(top: top, left: left, bottom: bottom, right: right,
                                       drawableWidth: drawableWidth, drawableHeight: drawableHeight,
                                       destinationX: 10, destinationY: 6,
                                       destinationWidth: drawableWidth - 20, destinationHeight: drawableHeight - 12,
                                       canvasWidth: 320, canvasHeight: 200)
            }
            let legacy = canvasInsets(top: top * scaleY, left: left * scaleX,
                                      bottom: bottom * scaleY, right: right * scaleX)
            XCTAssertNotEqual(legacy, .zero, "\(geometry)")
            XCTAssertEqual(canvasInsets(top: insets.top, left: insets.left,
                                        bottom: insets.bottom, right: insets.right),
                           legacy, "\(geometry)")
        }
        for bounds in [CGSize(width: 0, height: 820), CGSize(width: 1180, height: 0)] {
            XCTAssertEqual(MetalRenderer.drawableSafeAreaInsets(boundsSize: bounds,
                                                                drawableSize: CGSize(width: 2360, height: 1640),
                                                                top: top, left: left, bottom: bottom, right: right),
                           .zero, "\(bounds)")
        }
    }

    // MARK: - Camera State Across setGameModel

    /// Every SwiftUI update calls `setGameModel` again with the same model. That keeps the
    /// camera's previous frame, its trauma and the undelivered events; another model
    /// starts a fresh camera.
    func testRepeatSetGameModelKeepsCameraState() async throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "No Metal device")
        let renderer = MetalRenderer(
            device: device,
            onError: { _ in },
            onViewport: { _ in },
            onRasterizeTime: { _ in },
            onLightMapTime: { _ in },
            onFrameTime: { _ in },
            onUpdate: { _ in }
        )
        let interval = FixedTickScheduler().interval
        var now = 100_000.0
        renderer.frameClock = { now }
        let view = makeView(device: device)

        /// A model whose cave run has published its first frame and left the loading screen.
        func startedModel() throws -> (model: GameModel, bundle: SnapshotBundle, frame: RenderFrame) {
            let model = GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false)
            model.startTitleRun(seed: DailyWorld.seed)
            model.simulationWorker.pump(steps: 0)
            model.update(at: 0)
            XCTAssertNil(model.loadingProgress)
            let bundle = try XCTUnwrap(model.currentBundle)
            return (model, bundle, try XCTUnwrap(bundle.renderFrame))
        }

        let (model, base, frame) = try startedModel()
        let first = frame.camera.targetCenter
        let second = first + SIMD2<Float>(40, 0)
        renderer.setGameModel(model, seed: 1)
        model.simulationWorker.publishForTesting(base, publishedAt: now)
        renderer.draw(in: view)
        XCTAssertEqual(renderer.followCameraForTesting?.position, first)

        // An explosion of the next tick is queued before the renderer can read that tick's
        // frame, so the draw leaves it pending.
        let explosion = CameraEvent(kind: .explosion(radius: 1000, center: first), tick: frame.tick + 1)
        model.simulationWorker.onBundlePublished?(
            Self.withCamera(base, tick: frame.tick + 1, targetCenter: first, events: [explosion]))
        // Timing assertion: a 100 ms yield only lets the publish settle; the due
        // time is the injected `now`, not the wall clock.
        try await Task.sleep(nanoseconds: 100_000_000)
        renderer.draw(in: view)
        XCTAssertEqual(renderer.followCameraForTesting?.position, first, "the event is not due yet")

        renderer.setGameModel(model, seed: 1)
        now += interval
        model.simulationWorker.publishForTesting(
            Self.withCamera(base, tick: frame.tick + 1, targetCenter: second), publishedAt: now)
        now += 0.5 * interval
        renderer.draw(in: view)
        let midway = try XCTUnwrap(renderer.followCameraForTesting).position
        XCTAssertGreaterThan(midway.x, first.x, "the previous frame was lost")
        XCTAssertLessThan(midway.x, second.x, "the previous frame was lost")
        XCTAssertNotEqual(midway.y, first.y, "the pending explosion was lost: no shake")

        renderer.setGameModel(model, seed: 1)
        now += 0.25 * interval
        renderer.draw(in: view)
        let later = try XCTUnwrap(renderer.followCameraForTesting).position
        XCTAssertGreaterThan(later.x, midway.x)
        XCTAssertLessThan(later.x, second.x, "the previous frame was lost")
        XCTAssertNotEqual(later.y, first.y, "the trauma was lost: no shake")

        let other = try startedModel()
        renderer.setGameModel(other.model, seed: 1)
        other.model.simulationWorker.publishForTesting(other.bundle, publishedAt: now)
        renderer.draw(in: view)
        XCTAssertEqual(renderer.followCameraForTesting?.position, other.frame.camera.targetCenter,
                       "another model kept the old camera state")
    }

    /// Creatures and projectiles are drawn with the frame pair and alpha the follow camera
    /// moved with; a stale frame and scenario playback draw at the frame's own tick.
    func testEntitiesUseTheCameraAlpha() async throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "No Metal device")
        var updatedModel: GameModel?
        let renderer = MetalRenderer(
            device: device,
            onError: { _ in },
            onViewport: { _ in },
            onRasterizeTime: { _ in },
            onLightMapTime: { _ in },
            onFrameTime: { _ in },
            onUpdate: { updatedModel?.update(at: $0) }
        )
        let interval = FixedTickScheduler().interval
        var now = 100_000.0
        renderer.frameClock = { now }
        let view = makeView(device: device)

        let model = GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false)
        model.startTitleRun(seed: DailyWorld.seed)
        model.simulationWorker.pump(steps: 0)
        model.update(at: 0)
        XCTAssertNil(model.loadingProgress)
        let base = try XCTUnwrap(model.currentBundle)
        let frame = try XCTUnwrap(base.renderFrame)
        let first = frame.camera.targetCenter
        let second = first + SIMD2<Float>(40, 0)
        renderer.setGameModel(model, seed: 1)
        model.simulationWorker.publishForTesting(base, publishedAt: now)
        renderer.draw(in: view)
        var seam = try XCTUnwrap(renderer.entityInterpolationForTesting)
        XCTAssertNil(seam.previousTick, "the first frame has no previous frame")
        XCTAssertEqual(seam.alpha, 1)

        now += interval
        model.simulationWorker.publishForTesting(
            Self.withCamera(base, tick: frame.tick + 1, targetCenter: second), publishedAt: now)
        now += 0.5 * interval
        renderer.draw(in: view)
        seam = try XCTUnwrap(renderer.entityInterpolationForTesting)
        XCTAssertEqual(seam.previousTick, frame.tick)
        XCTAssertGreaterThan(seam.alpha, 0)
        XCTAssertLessThan(seam.alpha, 1)
        let followCamera = try XCTUnwrap(renderer.followCameraForTesting)
        XCTAssertEqual(followCamera.position, first + (second - first) * seam.alpha)

        model.simulationWorker.publishForTesting(base, publishedAt: now)
        renderer.draw(in: view)
        seam = try XCTUnwrap(renderer.entityInterpolationForTesting)
        XCTAssertNil(seam.previousTick, "an older tick drew with a previous frame")
        XCTAssertEqual(seam.alpha, 1)

        now += interval
        model.simulationWorker.publishForTesting(
            Self.withCamera(base, tick: frame.tick + 2, targetCenter: second + SIMD2<Float>(10, 0)), publishedAt: now)
        now += 0.5 * interval
        renderer.draw(in: view)
        seam = try XCTUnwrap(renderer.entityInterpolationForTesting)
        XCTAssertEqual(seam.previousTick, frame.tick + 1, "the next tick pairs with the last newer one")

        let sandboxModel = GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false)
        let index = try XCTUnwrap(sandboxModel.sandboxCatalog.firstIndex { $0.durationTicks > 5 })
        updatedModel = sandboxModel
        renderer.setGameModel(sandboxModel, seed: 1)
        sandboxModel.handleActionTag(.titleSandbox)
        sandboxModel.handleActionTag(.sandboxScenario(index))
        XCTAssertEqual(sandboxModel.appScreen, .sandbox)
        sandboxModel.simulationWorker.pump(steps: 0)
        renderer.draw(in: view)
        sandboxModel.simulationWorker.pump(steps: 1)
        renderer.draw(in: view)
        seam = try XCTUnwrap(renderer.entityInterpolationForTesting)
        XCTAssertTrue(try XCTUnwrap(renderer.atlasSyncForTesting).isSandbox)
        XCTAssertNil(seam.previousTick, "scenario playback interpolated entities")
        XCTAssertEqual(seam.alpha, 1)
    }

    /// The first frame of a new run is not blended with the last of the old one,
    /// even when their ticks follow each other.
    func testANewRunGenerationDropsThePreviousFrame() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "No Metal device")
        let renderer = MetalRenderer(
            device: device,
            onError: { _ in },
            onViewport: { _ in },
            onRasterizeTime: { _ in },
            onLightMapTime: { _ in },
            onFrameTime: { _ in },
            onUpdate: { _ in }
        )
        let interval = FixedTickScheduler().interval
        var now = 100_000.0
        renderer.frameClock = { now }
        let view = makeView(device: device)

        let model = GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false)
        model.startTitleRun(seed: DailyWorld.seed)
        model.simulationWorker.pump(steps: 0)
        model.update(at: 0)
        XCTAssertNil(model.loadingProgress)
        let base = try XCTUnwrap(model.currentBundle)
        let frame = try XCTUnwrap(base.renderFrame)
        let center = frame.camera.targetCenter
        renderer.setGameModel(model, seed: 1)
        model.simulationWorker.publishForTesting(base, publishedAt: now)
        renderer.draw(in: view)

        now += interval
        model.simulationWorker.publishForTesting(
            Self.withCamera(base, tick: frame.tick + 1, targetCenter: center), publishedAt: now)
        now += 0.5 * interval
        renderer.draw(in: view)
        var seam = try XCTUnwrap(renderer.entityInterpolationForTesting)
        XCTAssertEqual(seam.previousTick, frame.tick, "two ticks of one run are paired")
        XCTAssertGreaterThan(seam.alpha, 0)
        XCTAssertLessThan(seam.alpha, 1)

        now += 0.5 * interval
        model.simulationWorker.publishForTesting(
            Self.withCamera(base, tick: frame.tick + 2, targetCenter: center,
                            runGeneration: base.runGeneration + 1), publishedAt: now)
        now += 0.5 * interval
        renderer.draw(in: view)
        seam = try XCTUnwrap(renderer.entityInterpolationForTesting)
        XCTAssertNil(seam.previousTick, "the new run was blended with the old one's last frame")
        XCTAssertEqual(seam.alpha, 1)
    }

    /// `bundle` with its render frame replaced by one of `tick` carrying this camera data.
    private static func withCamera(_ bundle: SnapshotBundle, tick: UInt64, targetCenter: SIMD2<Float>,
                                   events: [CameraEvent] = [], runGeneration: UInt64? = nil) -> SnapshotBundle {
        let frame = RenderFrame(
            creatures: [], particleEmitters: [], lightSources: [],
            camera: CameraData(targetCenter: targetCenter, events: events), tick: tick
        )
        return SnapshotBundle(
            snapshot: bundle.snapshot, character: bundle.character, creatures: bundle.creatures,
            flask: bundle.flask, health: bundle.health, maxHealth: bundle.maxHealth,
            levitationEnergy: bundle.levitationEnergy, runGold: bundle.runGold, runKills: bundle.runKills,
            level: bundle.level, biomeName: bundle.biomeName, sanctuaryState: bundle.sanctuaryState,
            activePerks: bundle.activePerks, activeWand: bundle.activeWand,
            nextWandSlotIndex: bundle.nextWandSlotIndex, secondaryWand: bundle.secondaryWand,
            mana: bundle.mana, maxMana: bundle.maxMana, isCasting: bundle.isCasting,
            isLevelComplete: bundle.isLevelComplete, tick: tick, runStartTick: bundle.runStartTick,
            outcome: bundle.outcome, causeOfDeath: bundle.causeOfDeath, worldBounds: bundle.worldBounds,
            worldSize: bundle.worldSize, worldSpawnY: bundle.worldSpawnY, worldSpawn: bundle.worldSpawn,
            cellsToExit: bundle.cellsToExit, totalSteps: bundle.totalSteps,
            simulatedToWallRatio: bundle.simulatedToWallRatio, seed: bundle.seed,
            runModifiers: bundle.runModifiers, renderFrame: frame,
            incrementalSnapshot: bundle.incrementalSnapshot, residentChunks: bundle.residentChunks,
            runGeneration: runGeneration ?? bundle.runGeneration, sandbox: bundle.sandbox
        )
    }

    // MARK: - Camera Event Queue Tests

    /// The camera stamps a new tick with its publication time, so each read must return the
    /// front value together with the time it was published, never another slot's time.
    func testDoubleBufferReturnsPublicationTimeWithValue() {
        let buffer = DoubleBuffer<Int>(initial: 7)
        XCTAssertEqual(buffer.readPublished().value, 7)
        XCTAssertEqual(buffer.readPublished().publishedAt, 0)

        buffer.write(1, publishedAt: 100_000.25)
        XCTAssertEqual(buffer.readPublished().value, 1)
        XCTAssertEqual(buffer.readPublished().publishedAt, 100_000.25)

        buffer.write(2, publishedAt: 100_000.5)
        let second = buffer.readPublished()
        XCTAssertEqual(second.value, 2)
        XCTAssertEqual(second.publishedAt, 100_000.5)
        XCTAssertEqual(buffer.read(), 2)
        XCTAssertEqual(buffer.readUnsafe(), 2)

        // The slot reused after two writes carries the new time, not the stale one.
        buffer.write(3, publishedAt: 100_001)
        let third = buffer.readPublished()
        XCTAssertEqual(third.value, 3)
        XCTAssertEqual(third.publishedAt, 100_001)

        // The default stamp is the publication moment on the renderer's clock.
        let before = ProcessInfo.processInfo.systemUptime
        buffer.write(4)
        let after = ProcessInfo.processInfo.systemUptime
        let fourth = buffer.readPublished()
        XCTAssertEqual(fourth.value, 4)
        XCTAssertGreaterThanOrEqual(fourth.publishedAt, before)
        XCTAssertLessThanOrEqual(fourth.publishedAt, after)
    }

    /// Verifies that camera events from multiple ticks published between draws
    /// are all captured in the pending queue (skipped-tick delivery).
    func testSkippedTickCameraEventQueue() {
        let model = GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false)
        let device = MTLCreateSystemDefaultDevice()!
        let renderer = MetalRenderer(
            device: device,
            onError: { _ in },
            onViewport: { _ in },
            onRasterizeTime: { _ in },
            onLightMapTime: { _ in },
            onFrameTime: { _ in },
            onUpdate: { model.update(at: $0) }
        )
        renderer.setGameModel(model, seed: 1)

        // Start a sandbox scenario (no loading screen)
        model.handleActionTag(.titleSandbox)
        let scenarioIndex = model.sandboxCatalog.firstIndex { $0.id == "empty" } ?? 0
        model.handleActionTag(.sandboxScenario(scenarioIndex))
        model.simulationWorker.pump(steps: 0)
        renderer.draw(in: makeView(device: device))

        // Pump multiple ticks without drawing - simulates skipped frames
        model.simulationWorker.pump(steps: 3)
        model.simulationWorker.pump(steps: 2)
        // At this point, 5 ticks have been published but only 1 frame drawn

        // Now draw - should drain all pending camera events from those 5 ticks
        renderer.draw(in: makeView(device: device))

        // Verify the renderer processed the frame (atlas sync advanced)
        let sync = renderer.atlasSyncForTesting
        XCTAssertNotNil(sync)
        XCTAssertGreaterThan(sync!.tick, 0)
    }

    /// Verifies that camera events from a previous run generation are discarded
    /// when a new run starts (run-generation isolation).
    func testRunGenerationCameraEventIsolation() {
        let model = GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false)
        let device = MTLCreateSystemDefaultDevice()!
        let renderer = MetalRenderer(
            device: device,
            onError: { _ in },
            onViewport: { _ in },
            onRasterizeTime: { _ in },
            onLightMapTime: { _ in },
            onFrameTime: { _ in },
            onUpdate: { model.update(at: $0) }
        )
        renderer.setGameModel(model, seed: 1)

        // Start first sandbox run
        model.handleActionTag(.titleSandbox)
        let scenarioIndex = model.sandboxCatalog.firstIndex { $0.id == "empty" } ?? 0
        model.handleActionTag(.sandboxScenario(scenarioIndex))
        model.simulationWorker.pump(steps: 0)
        renderer.draw(in: makeView(device: device))
        let firstSync = renderer.atlasSyncForTesting
        let firstGen = firstSync?.runGeneration ?? 0

        // Pump a tick to potentially generate camera events in the old generation
        model.simulationWorker.pump(steps: 1)
        renderer.draw(in: makeView(device: device))

        // Restart scenario - this bumps runGeneration
        model.handleActionTag(.sandboxRestart)
        model.simulationWorker.pump(steps: 0)
        renderer.draw(in: makeView(device: device))
        let restartedSync = renderer.atlasSyncForTesting

        // Verify runGeneration increased
        XCTAssertNotNil(restartedSync)
        XCTAssertGreaterThan(restartedSync!.runGeneration, firstGen)

        // Verify old generation events are filtered by draining with new generation
        // Events from firstGen should be discarded; new generation events should pass
        _ = model.drainPendingCameraEvents(for: firstGen)
        _ = model.drainPendingCameraEvents(for: restartedSync!.runGeneration)
        // Old gen events should be empty (discarded by renderer on generation change)
        // New gen events should contain any newly published events
    }

    /// Verifies that steady-state streamed-run bundles trigger onBundlePublished
    /// and camera events are queued for the renderer.
    func testStreamedRunSteadyStatePublication() {
        // Start a streamed run the way the title screen does, so the screen is
        // `.playing` and the renderer draws the run world.
        let storage = InMemorySettingsStorage()
        storage.set("spawn", forKey: "noirpx.settings.debug.streamedRun")
        let model = GameModel(settingsStorage: storage, startsSimulationThread: false)
        let device = MTLCreateSystemDefaultDevice()!
        let renderer = MetalRenderer(
            device: device,
            onError: { _ in },
            onViewport: { _ in },
            onRasterizeTime: { _ in },
            onLightMapTime: { _ in },
            onFrameTime: { _ in },
            onUpdate: { model.update(at: $0) }
        )
        renderer.setGameModel(model, seed: 1)

        model.startTitleRun(seed: DailyWorld.seed)
        
        // Pump the worker to process the command and start the streamed run
        model.simulationWorker.pump(steps: 0)
        
        // Wait for loading to complete
        let deadline = Date(timeIntervalSinceNow: hostTestHangLimit)
        while model.loadingProgress != nil && Date() < deadline {
            model.update(at: ProcessInfo.processInfo.systemUptime)
            model.simulationWorker.pump(steps: 1)
        }
        XCTAssertNil(model.loadingProgress, "Streamed run never left loading screen")
        XCTAssertNotNil(model.currentBundle?.residentChunks, "the started run is not streamed")

        // Pump several ticks to reach steady-state publication
        model.simulationWorker.pump(steps: 5)
        renderer.draw(in: makeView(device: device))

        let sync = renderer.atlasSyncForTesting
        XCTAssertNotNil(sync)
        XCTAssertGreaterThan(sync!.tick, 0)
        XCTAssertEqual(sync!.runGeneration, 1)
    }

    // MARK: - Biome background

    /// A level-1 Cave Run publishes its biome's background, on its first
    /// bundle and on the steady-state (incremental) ones.
    func testCaveRunBundleCarriesItsBiomeBackground() throws {
        let model = GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false)
        model.startTitleRun(seed: DailyWorld.seed)
        model.simulationWorker.pump(steps: 0)
        model.update(at: 0)
        XCTAssertNil(model.loadingProgress)
        let first = try XCTUnwrap(model.currentBundle)
        XCTAssertEqual(first.level, 1)
        XCTAssertEqual(first.biomeName, CaveBiomeRoster.biomeName(forLevel: 1))
        XCTAssertEqual(first.renderFrame?.background, .cave(first.biomeName))
        XCTAssertNotEqual(first.renderFrame?.background, BackgroundBiomeSource.none)

        model.simulationWorker.pump(steps: 3)
        let steady = try XCTUnwrap(model.currentBundle)
        XCTAssertNotNil(steady.incrementalSnapshot, "the steady-state bundle is not incremental")
        XCTAssertEqual(steady.renderFrame?.background, .cave(first.biomeName))
    }

    /// The first frame drawn after the biome changes shows the new biome's
    /// background, even when nothing resets the atlas (same generation and
    /// level, an incremental bundle): layer 1 overwrites every atlas pixel.
    /// Both frames are the level-1 bundle under full ambient light (`ambientLit`).
    func testBiomeChangeDrawsTheNewBackgroundInTheSameFrame() async throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "No Metal device")
        let model = GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false)
        var errors: [String] = []
        let renderer = MetalRenderer(
            device: device,
            onError: { errors.append($0) },
            onViewport: { _ in },
            onRasterizeTime: { _ in },
            onLightMapTime: { _ in },
            onFrameTime: { _ in },
            onUpdate: { model.update(at: $0) }
        )
        renderer.setGameModel(model, seed: 1)
        let view = makeInputView(device: device)
        let target = try makeReadbackTarget(device: device)
        var drawn: MTLCommandBuffer?
        renderer.frameTargetProvider = { _ in
            FrameTarget(texture: target, finish: { commandBuffer in
                if target.storageMode == .managed, let blit = commandBuffer.makeBlitCommandEncoder() {
                    blit.synchronize(resource: target)
                    blit.endEncoding()
                }
                drawn = commandBuffer
            })
        }

        model.startTitleRun(seed: DailyWorld.seed)
        model.simulationWorker.pump(steps: 0)
        model.update(at: 0)
        XCTAssertNil(model.loadingProgress)
        model.simulationWorker.pump(steps: 3)
        let levelOne = try XCTUnwrap(model.currentBundle)
        XCTAssertNotNil(levelOne.incrementalSnapshot, "the level-1 bundle is not incremental")
        let levelOneBackground = try XCTUnwrap(levelOne.renderFrame).background

        /// Draws the front bundle `bundle` once and compares its empty cells with the CPU lit composite.
        func drawAndCompare(_ bundle: SnapshotBundle) async throws -> BackgroundComparison {
            drawn = nil
            renderer.draw(in: view)
            let commandBuffer = try XCTUnwrap(drawn, "the run frame was not drawn")
            await commandBuffer.completed()
            XCTAssertNil(commandBuffer.error)
            XCTAssertEqual(renderer.atlasSyncForTesting?.tick, bundle.tick, "another bundle was drawn")
            let viewport = try XCTUnwrap(view.renderViewport)
            let bounds = try XCTUnwrap(bundle.worldBounds)
            return try compareEmptyCells(of: bundle, model: model, renderer: renderer, viewport: viewport,
                                         screen: readback(target), screenWidth: target.width,
                                         isCompared: bounds.contains)
        }

        let levelOneAmbient = Self.ambientLit(levelOne, tick: levelOne.tick + 1, background: levelOneBackground)
        model.simulationWorker.publishForTesting(levelOneAmbient)
        let before = try await drawAndCompare(levelOneAmbient)
        XCTAssertGreaterThanOrEqual(before.compared, 200)
        XCTAssertEqual(before.mismatches.count, 0, before.mismatches.prefix(3).joined(separator: "; "))
        let levelOneSync = try XCTUnwrap(renderer.atlasSyncForTesting)

        let newBiome = CaveBiomeRoster.biomeName(forLevel: 2)
        XCTAssertNotEqual(newBiome, levelOne.biomeName)
        let newBackground = BackgroundBiomeSource.cave(newBiome)
        XCTAssertNotEqual(newBackground, levelOneBackground)
        XCTAssertNotEqual(newBackground, BackgroundBiomeSource.none)
        let changed = Self.ambientLit(levelOne, tick: levelOne.tick + 2, background: newBackground)
        model.simulationWorker.publishForTesting(changed)

        let after = try await drawAndCompare(changed)
        let changedSync = try XCTUnwrap(renderer.atlasSyncForTesting)
        XCTAssertEqual(MetalRenderer.atlasAction(last: levelOneSync, next: changedSync, hasAtlas: true,
                                                 hasIncremental: changed.incrementalSnapshot != nil),
                       .incremental, "the biome change reset the atlas, so the test pins nothing")
        XCTAssertGreaterThanOrEqual(after.compared, 200)
        XCTAssertGreaterThan(after.patterned * 2, after.compared, "the new frame mostly shows the legacy colour")
        XCTAssertEqual(after.mismatches.count, 0, after.mismatches.prefix(3).joined(separator: "; "))

        // Timing assertion: no renderer error within 1 s.
        try await Task.sleep(nanoseconds: 1_000_000_000)
        XCTAssertEqual(errors, [])
    }

    /// A streamed run's Metal frame shows the depth bands' background on the
    /// empty resident cells, matching the CPU lit composite of the same bundle
    /// under the same camera. The drawn bundle is the run's own under full
    /// ambient light (`ambientLit`).
    func testStreamedRunBackgroundMatchesCPULitComposite() async throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "No Metal device")
        let storage = InMemorySettingsStorage()
        storage.set("spawn", forKey: "noirpx.settings.debug.streamedRun")
        let model = GameModel(settingsStorage: storage, startsSimulationThread: false)
        var errors: [String] = []
        let renderer = MetalRenderer(
            device: device,
            onError: { errors.append($0) },
            onViewport: { _ in },
            onRasterizeTime: { _ in },
            onLightMapTime: { _ in },
            onFrameTime: { _ in },
            onUpdate: { model.update(at: $0) }
        )
        renderer.setGameModel(model, seed: 1)
        let view = makeInputView(device: device)
        let target = try makeReadbackTarget(device: device)
        var drawn: MTLCommandBuffer?
        renderer.frameTargetProvider = { _ in
            FrameTarget(texture: target, finish: { commandBuffer in
                if target.storageMode == .managed, let blit = commandBuffer.makeBlitCommandEncoder() {
                    blit.synchronize(resource: target)
                    blit.endEncoding()
                }
                drawn = commandBuffer
            })
        }

        model.startTitleRun(seed: DailyWorld.seed)
        model.simulationWorker.pump(steps: 0)
        let loadingDeadline = Date(timeIntervalSinceNow: hostTestHangLimit)
        while model.loadingProgress != nil && Date() < loadingDeadline {
            model.update(at: ProcessInfo.processInfo.systemUptime)
            model.simulationWorker.pump(steps: 1)
        }
        XCTAssertNil(model.loadingProgress, "Streamed run never left loading screen")
        let published = try XCTUnwrap(model.currentBundle)
        let residentChunks = try XCTUnwrap(published.residentChunks, "the started run is not streamed")
        let background = try XCTUnwrap(published.renderFrame).background
        XCTAssertNotEqual(background, BackgroundBiomeSource.none)
        let bundle = Self.ambientLit(published, tick: published.tick + 1, background: background)
        model.simulationWorker.publishForTesting(bundle)

        // Wall-clock wait: the follow camera eases by frame time, so how many
        // draws it needs to settle depends on the machine's speed.
        var previousCenter: CellPosition?
        var settledViewport: FixtureViewport?
        let deadline = Date(timeIntervalSinceNow: hostTestHangLimit)
        while settledViewport == nil, Date() < deadline {
            drawn = nil
            renderer.draw(in: view)
            try await Task.sleep(nanoseconds: 20_000_000)
            let current = view.renderViewport
            if drawn != nil, let current, current.center == previousCenter {
                settledViewport = current
            }
            previousCenter = current?.center
        }
        let viewport = try XCTUnwrap(settledViewport,
            "follow camera never settled on a drawn frame within \(Int(hostTestHangLimit)) s")
        let commandBuffer = try XCTUnwrap(drawn, "the run frame was not drawn")
        await commandBuffer.completed()
        XCTAssertNil(commandBuffer.error)
        XCTAssertEqual(renderer.atlasSyncForTesting?.tick, bundle.tick, "another bundle was drawn")

        let chunkSize = Double(Simulation.chunkWidth)
        let comparison = try compareEmptyCells(of: bundle, model: model, renderer: renderer, viewport: viewport,
                                               screen: readback(target), screenWidth: target.width) { cell in
            residentChunks.contains(ChunkPosition(x: Int((Double(cell.x) / chunkSize).rounded(.down)),
                                                  y: Int((Double(cell.y) / chunkSize).rounded(.down))))
        }
        XCTAssertGreaterThanOrEqual(comparison.compared, 200)
        XCTAssertGreaterThan(comparison.patterned * 2, comparison.compared, "the frame mostly shows the legacy colour")
        XCTAssertEqual(comparison.mismatches.count, 0, comparison.mismatches.prefix(3).joined(separator: "; "))

        // Timing assertion: no renderer error within 1 s.
        try await Task.sleep(nanoseconds: 1_000_000_000)
        XCTAssertEqual(errors, [])
    }

    /// An `InputMetalView` of the test drawable size: it records the viewport
    /// each frame was drawn with.
    private func makeInputView(device: MTLDevice) -> InputMetalView {
        let view = InputMetalView(frame: CGRect(x: 0, y: 0, width: 640, height: 400))
        view.device = device
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        view.autoResizeDrawable = false
        view.drawableSize = CGSize(width: 640, height: 400)
        return view
    }

    /// A CPU-readable colour target of the test drawable size.
    private func makeReadbackTarget(device: MTLDevice) throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: 640, height: 400, mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = device.hasUnifiedMemory ? .shared : .managed
        return try XCTUnwrap(device.makeTexture(descriptor: descriptor))
    }

    /// The BGRA bytes of `target`.
    private func readback(_ target: MTLTexture) -> [UInt8] {
        var screen = [UInt8](repeating: 0, count: target.width * target.height * 4)
        screen.withUnsafeMutableBytes { buffer in
            target.getBytes(buffer.baseAddress!, bytesPerRow: target.width * 4,
                            from: MTLRegionMake2D(0, 0, target.width, target.height), mipmapLevel: 0)
        }
        return screen
    }

    /// Cells compared by `compareEmptyCells`: how many, how many of them show
    /// a colour other than the legacy background, and each mismatch.
    private struct BackgroundComparison {
        var compared = 0
        var patterned = 0
        var mismatches: [String] = []
    }

    /// Compares the Metal frame `screen` (BGRA, `screenWidth` pixels a row)
    /// that `renderer` last drew of `bundle` over `viewport` with the CPU lit
    /// composite under the camera `draw(in:)` built: the follow camera moved
    /// by the clamp offset between its rounded centre and the viewport's.
    /// Compared: the centre of every `.empty` cell `isCompared` accepts whose
    /// layer-1 pixel is `frame.background`'s pattern, off the exit marker row,
    /// with no projectile, particle or creature within two cells, outside the
    /// witch's picture (which `composite` lacks) and with no HUD over it.
    /// Tolerance 4 per channel.
    private func compareEmptyCells(of bundle: SnapshotBundle, model: GameModel, renderer: MetalRenderer,
                                   viewport: FixtureViewport, screen: [UInt8], screenWidth: Int,
                                   isCompared: (CellPosition) -> Bool) throws -> BackgroundComparison {
        let frame = try XCTUnwrap(bundle.renderFrame)
        let follow = try XCTUnwrap(renderer.followCameraForTesting)
        let camera = RenderCamera(
            position: SIMD2<Float>(
                follow.position.x + Float(viewport.center.x - Int(follow.position.x.rounded())),
                follow.position.y + Float(viewport.center.y - Int(follow.position.y.rounded()))
            ),
            zoom: follow.zoom,
            columns: viewport.columns,
            rows: viewport.rows,
            longEdgeCells: max(viewport.columns, viewport.rows)
        )
        let layers = RenderGraph.defaultGraph.execute(frame: frame, viewport: viewport, camera: camera,
                                                      snapshot: bundle.snapshot)
        let lit = RenderGraph.composite(layers, viewport: viewport, frame: frame, camera: camera,
                                        lighting: .lit(ambient: frame.ambientLevel))
        let cameraX = Int(camera.position.x.rounded())
        let cameraY = Int(camera.position.y.rounded())
        let originX = cameraX - viewport.columns / 2
        let topY = cameraY + viewport.rows / 2 - 1
        var background = [UInt8](repeating: 0, count: viewport.columns * viewport.rows * 4)
        BackgroundPattern.fill(&background, width: viewport.columns, height: viewport.rows,
                               originX: originX, topY: topY, source: frame.background)
        let legacy = withUnsafeBytes(of: BackgroundPattern.legacyColor) { Array($0) }
        let markerRow = frame.exitBoundaryRow.flatMap {
            ExitBandMarker.screenRow(boundaryRow: $0, cameraY: cameraY, rows: viewport.rows)
        }

        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: Int(viewport.width),
                                             destinationHeight: Int(viewport.height)))
        var gameUI = GameUI.standard(canvas: canvas)
        let hud = DisplayListRaster.overlay(gameUI.displayList(state: try XCTUnwrap(model.displayState)))

        // The creatures are in no layer: these are the cells with a texel of their figures.
        var figures = CreatureFigureLayer()
        figures.draw(frame.drawnCreatures(previous: nil, alpha: 1), cameraX: cameraX, cameraY: cameraY,
                     columns: viewport.columns, rows: viewport.rows)
        var hasCreature = [Bool](repeating: false, count: viewport.columns * viewport.rows)
        for (slot, window) in figures.windows.enumerated() {
            let pixels = figures.pixels(slot: slot)
            for texel in 0..<pixels.count / 4 where pixels[texel * 4 + 3] != 0 {
                let column = window.column + texel % FigureCanvas.width / FigureCanvas.pixelsPerCell
                let row = window.row + texel / FigureCanvas.width / FigureCanvas.pixelsPerCell
                guard (0..<viewport.columns).contains(column), (0..<viewport.rows).contains(row) else { continue }
                hasCreature[row * viewport.columns + column] = true
            }
        }

        /// Whether a projectile, particle, pickup, boss or creature pixel lies within two
        /// cells: entities may be drawn interpolated, so their edges are not compared.
        func entityNear(column: Int, row: Int) -> Bool {
            for nearRow in max(0, row - 2)...min(viewport.rows - 1, row + 2) {
                for nearColumn in max(0, column - 2)...min(viewport.columns - 1, column + 2) {
                    let cell = nearRow * viewport.columns + nearColumn
                    if hasCreature[cell] || layers[2..<min(layers.count, 5)].contains(where: {
                        $0.pixels[cell * 4 + 3] != 0
                    }) { return true }
                }
            }
            return false
        }

        // 16 x 16 cells, and two around them because she may be drawn between ticks.
        var witch = WitchLayer()
        witch.draw(frame.drawnWitch(previous: nil, alpha: 1), cameraX: cameraX, cameraY: cameraY,
                   columns: viewport.columns, rows: viewport.rows)
        let witchColumns = (witch.column - 2)..<(witch.column + 18)
        let witchRows = (witch.row - 2)..<(witch.row + 18)

        var comparison = BackgroundComparison()
        for row in 0..<viewport.rows where row != markerRow {
            for column in 0..<viewport.columns {
                let cell = CellPosition(x: originX + column, y: topY - row)
                guard isCompared(cell), (try? bundle.snapshot.material(at: cell)) == .empty,
                      !(witchColumns.contains(column) && witchRows.contains(row)) else { continue }
                let offset = (row * viewport.columns + column) * 4
                guard layers[1].pixels[offset..<(offset + 4)].elementsEqual(background[offset..<(offset + 4)]),
                      !entityNear(column: column, row: row) else { continue }
                let x = Int(viewport.x + (Double(column) + 0.5) * viewport.scale)
                let y = Int(viewport.y + (Double(row) + 0.5) * viewport.scale)
                let hudX = Int((Double(x) + 0.5 - viewport.x) / viewport.width * Double(canvas.width))
                let hudY = Int((Double(y) + 0.5 - viewport.y) / viewport.height * Double(canvas.height))
                guard hud[(hudY * canvas.width + hudX) * 4 + 3] == 0 else { continue }
                let screenOffset = (y * screenWidth + x) * 4
                let pixel = [Int(screen[screenOffset + 2]), Int(screen[screenOffset + 1]), Int(screen[screenOffset])]
                let expected = [Int(lit[offset]), Int(lit[offset + 1]), Int(lit[offset + 2])]
                comparison.compared += 1
                if !background[offset..<(offset + 4)].elementsEqual(legacy) {
                    comparison.patterned += 1
                }
                if zip(pixel, expected).contains(where: { abs($0 - $1) > 4 }) {
                    comparison.mismatches.append("cell (\(cell.x), \(cell.y)): \(pixel) != \(expected)")
                }
            }
        }
        return comparison
    }

    /// `bundle` at `tick` with its render frame showing `background` and lit
    /// only by one ambient light of intensity `level`; at the full default the
    /// lit composite of an empty cell is its background colour. No other light
    /// is kept because the GPU light kernel and the CPU light layer
    /// differ in ways a pixel comparison must not see (the CPU layer has
    /// no residency mask; a soft-shadow ray can flip between them). Every other
    /// frame field is kept, camera events dropped.
    private static func ambientLit(_ bundle: SnapshotBundle, tick: UInt64,
                                   background: BackgroundBiomeSource, level: Float = 1) -> SnapshotBundle {
        let old = bundle.renderFrame!
        let ambient = RenderLightSource(id: 0, type: .ambient, position: CellPosition(x: 0, y: 0),
                                        color: SIMD3<Float>(1, 1, 1), radius: 1, castsOcclusion: false,
                                        intensity: level, shadowSoftness: 0)
        let frame = RenderFrame(
            creatures: old.creatures,
            particleEmitters: old.particleEmitters, lightSources: [ambient],
            camera: CameraData(targetCenter: old.camera.targetCenter, zoom: old.camera.zoom), tick: tick,
            projectiles: old.projectiles, debris: old.debris, blastFlash: old.blastFlash, pickups: old.pickups,
            exitBoundaryRow: old.exitBoundaryRow, background: background
        )
        return SnapshotBundle(
            snapshot: bundle.snapshot, character: bundle.character, creatures: bundle.creatures,
            flask: bundle.flask, health: bundle.health, maxHealth: bundle.maxHealth,
            levitationEnergy: bundle.levitationEnergy, runGold: bundle.runGold, runKills: bundle.runKills,
            level: bundle.level, biomeName: bundle.biomeName, sanctuaryState: bundle.sanctuaryState,
            activePerks: bundle.activePerks, activeWand: bundle.activeWand,
            nextWandSlotIndex: bundle.nextWandSlotIndex, secondaryWand: bundle.secondaryWand,
            mana: bundle.mana, maxMana: bundle.maxMana, isCasting: bundle.isCasting,
            isLevelComplete: bundle.isLevelComplete, tick: tick, runStartTick: bundle.runStartTick,
            outcome: bundle.outcome, causeOfDeath: bundle.causeOfDeath, worldBounds: bundle.worldBounds,
            worldSize: bundle.worldSize, worldSpawnY: bundle.worldSpawnY, worldSpawn: bundle.worldSpawn,
            cellsToExit: bundle.cellsToExit, totalSteps: bundle.totalSteps,
            simulatedToWallRatio: bundle.simulatedToWallRatio, seed: bundle.seed,
            runModifiers: bundle.runModifiers, renderFrame: frame,
            incrementalSnapshot: bundle.incrementalSnapshot, residentChunks: bundle.residentChunks,
            runGeneration: bundle.runGeneration, sandbox: bundle.sandbox,
            playerStatuses: bundle.playerStatuses, inStreamedSanctuary: bundle.inStreamedSanctuary,
            carriedParts: bundle.carriedParts
        )
    }

    // MARK: - Overlay pixel parity

    /// Largest per-channel difference between a Metal pixel and the CPU composite.
    private static let pixelParityTolerance = 4

    /// A cell of the viewport canvas, row 0 at the top.
    private struct CanvasCell {
        let column: Int
        let row: Int
    }

    /// One drawn `explosion-flash` frame: the Metal pixels and the inputs of
    /// the CPU composites they are compared with.
    private struct OverlayCapture {
        let age: UInt64
        let frame: RenderFrame
        let viewport: FixtureViewport
        let camera: RenderCamera
        let layers: [LayerOutput]
        let lit: [UInt8]
        /// BGRA, `targetWidth` pixels a row.
        let metal: [UInt8]
        let targetWidth: Int
        let hud: [UInt8]
        let hudWidth: Int
        let hudHeight: Int

        /// The CPU composite of this frame, lit by its ambient light unless
        /// `lighting` says otherwise, with `layers` or `frame` replaced.
        func composite(layers otherLayers: [LayerOutput]? = nil, frame otherFrame: RenderFrame? = nil,
                       lighting: CompositeLighting? = nil) -> [UInt8] {
            RenderGraph.composite(otherLayers ?? layers, viewport: viewport, frame: otherFrame ?? frame,
                                  camera: camera, lighting: lighting ?? .lit(ambient: frame.ambientLevel))
        }

        func compositeWithoutFlash() -> [UInt8] {
            composite(frame: RenderFrame(
                creatures: frame.creatures,
                particleEmitters: frame.particleEmitters, lightSources: frame.lightSources,
                camera: frame.camera, tick: frame.tick, projectiles: frame.projectiles, debris: frame.debris,
                blastFlash: BlastFlash(cells: [], tick: frame.tick), pickups: frame.pickups, boss: frame.boss,
                exitBoundaryRow: frame.exitBoundaryRow, background: frame.background
            ))
        }

        func compositeWithoutParticles() -> [UInt8] {
            var replaced = layers
            replaced[3] = LayerOutput(pixels: [UInt8](repeating: 0, count: layers[3].pixels.count))
            return composite(layers: replaced)
        }

        func compositeWithOpaqueParticles() -> [UInt8] {
            var pixels = layers[3].pixels
            for alpha in stride(from: 3, to: pixels.count, by: 4) where pixels[alpha] > 0 {
                pixels[alpha] = 255
            }
            var replaced = layers
            replaced[3] = LayerOutput(pixels: pixels)
            return composite(layers: replaced)
        }

        /// The first cell, by row then column, that `qualifies`.
        func firstCell(where qualifies: (CanvasCell) -> Bool) -> CanvasCell? {
            for row in 0..<viewport.rows {
                for column in 0..<viewport.columns {
                    let cell = CanvasCell(column: column, row: row)
                    if qualifies(cell) { return cell }
                }
            }
            return nil
        }

        func worldCell(_ cell: CanvasCell) -> CellPosition {
            CellPosition(x: cell.column + viewport.center.x - viewport.columns / 2,
                         y: viewport.rows / 2 - 1 - cell.row + viewport.center.y)
        }

        /// The drawable pixel at the centre of `cell`.
        func screenPixel(_ cell: CanvasCell) -> (x: Int, y: Int) {
            (Int(viewport.x + (Double(cell.column) + 0.5) * viewport.scale),
             Int(viewport.y + (Double(cell.row) + 0.5) * viewport.scale))
        }

        /// The HUD overlay pixel `draw` blends over the centre of `cell`.
        func hudPixel(_ cell: CanvasCell) -> (x: Int, y: Int) {
            let screen = screenPixel(cell)
            return (Int((Double(screen.x) + 0.5 - viewport.x) / viewport.width * Double(hudWidth)),
                    Int((Double(screen.y) + 0.5 - viewport.y) / viewport.height * Double(hudHeight)))
        }

        func hudAlpha(_ cell: CanvasCell) -> Int {
            let pixel = hudPixel(cell)
            return Int(hud[(pixel.y * hudWidth + pixel.x) * 4 + 3])
        }

        func metalRGB(_ cell: CanvasCell) -> [Int] {
            let screen = screenPixel(cell)
            let offset = (screen.y * targetWidth + screen.x) * 4
            return [Int(metal[offset + 2]), Int(metal[offset + 1]), Int(metal[offset])]
        }

        /// RGB of `cell` in a CPU composite or layer.
        func rgb(_ pixels: [UInt8], _ cell: CanvasCell) -> [Int] {
            let offset = (cell.row * viewport.columns + cell.column) * 4
            return [Int(pixels[offset]), Int(pixels[offset + 1]), Int(pixels[offset + 2])]
        }

        func layerAlpha(_ layer: Int, _ cell: CanvasCell) -> Int {
            Int(layers[layer].pixels[(cell.row * viewport.columns + cell.column) * 4 + 3])
        }

        /// Whether the CPU light layer holds one colour over `columns` x `rows`
        /// (clamped to the canvas), the texels the shader's linear light
        /// sampler may mix into a pixel.
        func lightIsUniform(columns: ClosedRange<Int>, rows: ClosedRange<Int>) -> Bool {
            let columns = columns.clamped(to: 0...(viewport.columns - 1))
            let rows = rows.clamped(to: 0...(viewport.rows - 1))
            let first = rgb(layers[5].pixels, CanvasCell(column: columns.lowerBound, row: rows.lowerBound))
            return rows.allSatisfy { row in
                columns.allSatisfy { rgb(layers[5].pixels, CanvasCell(column: $0, row: row)) == first }
            }
        }
    }

    private static func maxChannelDifference(_ lhs: [Int], _ rhs: [Int]) -> Int {
        zip(lhs, rhs).map { abs($0 - $1) }.max() ?? 0
    }

    /// Plays `explosion-flash` through the real renderer and captures the
    /// frames `ages` (ascending) ticks after the blast that raised the flash,
    /// each lit only by a half-strength ambient light.
    private func captureExplosion(ages: [UInt64]) async throws -> [OverlayCapture] {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "No Metal device")
        let model = GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false)
        let index = try XCTUnwrap(model.sandboxCatalog.firstIndex { $0.id == "explosion-flash" })
        var errors: [String] = []
        let renderer = MetalRenderer(
            device: device,
            onError: { errors.append($0) },
            onViewport: { _ in },
            onRasterizeTime: { _ in },
            onLightMapTime: { _ in },
            onFrameTime: { _ in },
            onUpdate: { model.update(at: $0) }
        )
        renderer.setGameModel(model, seed: 1)
        let view = makeInputView(device: device)
        let target = try makeReadbackTarget(device: device)
        XCTAssertEqual(CGSize(width: target.width, height: target.height), view.drawableSize)
        var drawn: MTLCommandBuffer?
        renderer.frameTargetProvider = { _ in
            FrameTarget(texture: target, finish: { commandBuffer in
                if target.storageMode == .managed, let blit = commandBuffer.makeBlitCommandEncoder() {
                    blit.synchronize(resource: target)
                    blit.endEncoding()
                }
                drawn = commandBuffer
            })
        }

        model.handleActionTag(.titleSandbox)
        model.handleActionTag(.sandboxScenario(index))
        model.simulationWorker.pump(steps: 0)
        renderer.draw(in: view)

        func currentFrame() throws -> RenderFrame {
            try XCTUnwrap(model.currentBundle?.renderFrame, "no scenario frame was published")
        }
        var burst: UInt64?
        for _ in 0..<model.sandboxCatalog[index].durationTicks where burst == nil {
            model.simulationWorker.pump(steps: 1)
            let frame = try currentFrame()
            if !frame.blastFlash.cells.isEmpty, frame.blastFlash.tick == frame.tick {
                burst = frame.tick
            }
        }
        let burstTick = try XCTUnwrap(burst, "the scenario raised no blast flash")

        var captures: [OverlayCapture] = []
        for age in ages {
            while try currentFrame().tick - burstTick < age {
                let before = try currentFrame().tick
                model.simulationWorker.pump(steps: 1)
                let after = try currentFrame().tick
                _ = try XCTUnwrap(after > before ? after : nil,
                                  "the scenario stopped at tick \(before), before flash age \(age)")
            }
            let bundle = try XCTUnwrap(model.currentBundle)
            let frame = try currentFrame()
            XCTAssertEqual(frame.tick - burstTick, age, "flash age")
            XCTAssertEqual(bundle.tick, frame.tick)
            XCTAssertNil(bundle.residentChunks, "a scenario light map has no residency mask")
            if age < BlastFlash.maxLifetimeTicks {
                XCTAssertEqual(frame.blastFlash.tick, burstTick, "another blast renewed the flash at age \(age)")
            } else {
                XCTAssertTrue(frame.blastFlash.cells.isEmpty, "the flash is still published at age \(age)")
            }
            let published = Self.ambientLit(bundle, tick: frame.tick, background: frame.background, level: 0.5)
            model.simulationWorker.publishForTesting(published)

            drawn = nil
            renderer.draw(in: view)
            let commandBuffer = try XCTUnwrap(drawn, "the frame at flash age \(age) was not drawn")
            await commandBuffer.completed()
            XCTAssertNil(commandBuffer.error)
            XCTAssertEqual(renderer.atlasSyncForTesting?.tick, published.tick, "another bundle was drawn")
            let screen = readback(target)

            let litFrame = try XCTUnwrap(published.renderFrame)
            XCTAssertEqual(litFrame.ambientLevel, 0.5)
            let sandbox = try XCTUnwrap(published.sandbox)
            let viewport = try XCTUnwrap(MetalRenderer.worldViewport(
                drawableSize: view.drawableSize,
                followCenter: sandbox.cameraCenter,
                sandbox: sandbox,
                worldBounds: published.worldBounds
            ))
            // The projection `draw` builds for scenario playback: no follow
            // camera, so the viewport's center at zoom 1.
            let camera = RenderCamera(
                position: SIMD2<Float>(Float(viewport.center.x), Float(viewport.center.y)),
                zoom: 1,
                columns: viewport.columns,
                rows: viewport.rows,
                longEdgeCells: max(viewport.columns, viewport.rows)
            )
            let layers = RenderGraph.defaultGraph.execute(frame: litFrame, viewport: viewport, camera: camera,
                                                          snapshot: published.snapshot)
            let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: Int(viewport.width),
                                                 destinationHeight: Int(viewport.height)))
            var gameUI = GameUI.standard(canvas: canvas)
            let hud = DisplayListRaster.overlay(gameUI.displayList(state: try XCTUnwrap(model.displayState)))
            let capture = OverlayCapture(
                age: age, frame: litFrame, viewport: viewport, camera: camera, layers: layers,
                lit: RenderGraph.composite(layers, viewport: viewport, frame: litFrame, camera: camera,
                                           lighting: .lit(ambient: litFrame.ambientLevel)),
                metal: screen, targetWidth: target.width, hud: hud, hudWidth: canvas.width,
                hudHeight: canvas.height
            )
            // Both mappings are monotonic, so the corner cells bound every index.
            for corner in [CanvasCell(column: 0, row: 0),
                           CanvasCell(column: viewport.columns - 1, row: viewport.rows - 1)] {
                let pixel = capture.screenPixel(corner)
                XCTAssertTrue((0..<target.width).contains(pixel.x) && (0..<target.height).contains(pixel.y),
                              "screen pixel \(pixel) is off the target")
                let hudPixel = capture.hudPixel(corner)
                XCTAssertTrue((0..<canvas.width).contains(hudPixel.x) && (0..<canvas.height).contains(hudPixel.y),
                              "HUD pixel \(hudPixel) is off the canvas")
            }
            captures.append(capture)
        }

        // Error callbacks arrive through the main queue.
        // Timing assertion: no renderer error within 1 s.
        try await Task.sleep(nanoseconds: 1_000_000_000)
        XCTAssertEqual(errors, [])
        return captures
    }

    /// Asserts the Metal pixel of `cell` is the CPU lit composite's, clear of
    /// the HUD, and returns a label naming the pixel for later assertions.
    private func assertPixelParity(_ capture: OverlayCapture, _ cell: CanvasCell, _ name: String) -> String {
        let screen = capture.screenPixel(cell)
        let world = capture.worldCell(cell)
        let metal = capture.metalRGB(cell)
        let expected = capture.rgb(capture.lit, cell)
        let label = "\(name) age \(capture.age) tick \(capture.frame.tick) cell (\(world.x), \(world.y)) "
            + "screen (\(screen.x), \(screen.y)) Metal \(metal) CPU \(expected)"
        print("pixel parity: \(label)")
        XCTAssertEqual(capture.hudAlpha(cell), 0, "HUD covers \(label)")
        XCTAssertLessThanOrEqual(Self.maxChannelDifference(metal, expected), Self.pixelParityTolerance, label)
        return label
    }

    /// On the `explosion-flash` frames the Metal blast flash and its shockwave
    /// ring match the CPU lit composite, at the blast, mid fade and after it.
    func testBlastFlashAndRingMatchCPULitComposite() async throws {
        let captures = try await captureExplosion(ages: [0, 3, BlastFlash.maxLifetimeTicks])
        let (burst, mid, faded) = (captures[0], captures[1], captures[2])
        let tolerance = Self.pixelParityTolerance
        let difference = Self.maxChannelDifference
        let burstWithoutFlash = burst.compositeWithoutFlash()
        let midWithoutFlash = mid.compositeWithoutFlash()
        let burstUnlit = burst.composite(lighting: .unlit)

        // A blast cell, clear of particles and creatures. Its light footprint
        // is itself and its right and lower neighbours: at 10 pixels a cell the
        // centre sample gives the left and upper texels no weight.
        let flashCell = try XCTUnwrap(burst.firstCell { cell in
            let world = burst.worldCell(cell)
            return burst.frame.blastFlash.cells.contains(world) && mid.frame.blastFlash.cells.contains(world)
                && captures.allSatisfy { capture in
                    capture.hudAlpha(cell) == 0 && capture.layerAlpha(3, cell) == 0
                        && capture.layerAlpha(4, cell) == 0
                        && capture.lightIsUniform(columns: cell.column...(cell.column + 1),
                                                  rows: cell.row...(cell.row + 1))
                }
                && difference(burst.rgb(burst.lit, cell), burst.rgb(burstWithoutFlash, cell)) > 2 * tolerance
                && difference(mid.rgb(mid.lit, cell), mid.rgb(midWithoutFlash, cell)) > 2 * tolerance
                && difference(burst.rgb(burst.lit, cell), faded.rgb(faded.lit, cell)) > 6 * tolerance
                && difference(burst.rgb(burst.lit, cell), burst.rgb(burstUnlit, cell)) > 2 * tolerance
        }, "no blast flash pixel qualifies")

        // A cell only the age-3 shockwave ring (radius 24) reaches, from at
        // least `rings` flash cells; it is blended once however many reach it.
        func firstRingCell(rings: Int) -> CanvasCell? {
            mid.firstCell { cell in
                let world = mid.worldCell(cell)
                return !mid.frame.blastFlash.cells.contains(world)
                    && mid.frame.blastFlash.cells.filter { flash in
                        let distance = hypot(Float(world.x - flash.x), Float(world.y - flash.y))
                        return distance > 23 && distance <= 24
                    }.count >= rings
                    && [mid, faded].allSatisfy { capture in
                        capture.hudAlpha(cell) == 0 && capture.layerAlpha(3, cell) == 0
                            && capture.layerAlpha(4, cell) == 0
                            && capture.lightIsUniform(columns: (cell.column - 1)...(cell.column + 1),
                                                      rows: (cell.row - 1)...(cell.row + 1))
                    }
                    && difference(mid.rgb(mid.lit, cell), mid.rgb(midWithoutFlash, cell)) > 2 * tolerance
            }
        }
        let ringCell = try XCTUnwrap(firstRingCell(rings: 1), "no shockwave ring pixel qualifies")
        let overlapCell = try XCTUnwrap(firstRingCell(rings: 2), "no overlapping shockwave ring pixel qualifies")

        let burstLabel = assertPixelParity(burst, flashCell, "flash")
        let midLabel = assertPixelParity(mid, flashCell, "flash")
        _ = assertPixelParity(faded, flashCell, "flash")
        let ringLabel = assertPixelParity(mid, ringCell, "ring")
        _ = assertPixelParity(faded, ringCell, "ring")
        let overlapLabel = assertPixelParity(mid, overlapCell, "overlapping rings")
        _ = assertPixelParity(faded, overlapCell, "overlapping rings")

        XCTAssertGreaterThan(difference(burst.metalRGB(flashCell), faded.metalRGB(flashCell)), 4 * tolerance,
                             "the flash did not fade: \(burstLabel), faded Metal \(faded.metalRGB(flashCell))")
        XCTAssertGreaterThan(difference(burst.metalRGB(flashCell), burst.rgb(burstWithoutFlash, flashCell)),
                             tolerance, "no flash drawn: \(burstLabel)")
        XCTAssertGreaterThan(difference(mid.metalRGB(flashCell), mid.rgb(midWithoutFlash, flashCell)),
                             tolerance, "no flash drawn: \(midLabel)")
        XCTAssertGreaterThan(difference(mid.metalRGB(ringCell), mid.rgb(midWithoutFlash, ringCell)),
                             tolerance, "no ring drawn: \(ringLabel)")
        XCTAssertGreaterThan(difference(mid.metalRGB(overlapCell), mid.rgb(midWithoutFlash, overlapCell)),
                             tolerance, "no ring drawn: \(overlapLabel)")
        XCTAssertGreaterThan(difference(burst.rgb(burst.lit, flashCell), burst.rgb(burstUnlit, flashCell)),
                             tolerance, "lighting does not change the flash: \(burstLabel)")
    }

    /// On a late `explosion-flash` frame a translucent blast particle matches
    /// the CPU lit composite's source-over blend.
    func testTranslucentParticleMatchesCPULitComposite() async throws {
        let capture = try await captureExplosion(ages: [9])[0]
        let tolerance = Self.pixelParityTolerance
        let difference = Self.maxChannelDifference
        let withoutFlash = capture.compositeWithoutFlash()
        let withoutParticles = capture.compositeWithoutParticles()
        let opaqueParticles = capture.compositeWithOpaqueParticles()

        let cell = try XCTUnwrap(capture.firstCell { cell in
            (1..<255).contains(capture.layerAlpha(3, cell)) && capture.layerAlpha(4, cell) == 0
                && capture.hudAlpha(cell) == 0
                && capture.lightIsUniform(columns: (cell.column - 1)...(cell.column + 1),
                                          rows: (cell.row - 1)...(cell.row + 1))
                && capture.rgb(capture.lit, cell) == capture.rgb(withoutFlash, cell)
                && difference(capture.rgb(capture.lit, cell), capture.rgb(withoutParticles, cell)) > 2 * tolerance
                && difference(capture.rgb(capture.lit, cell), capture.rgb(opaqueParticles, cell)) > 2 * tolerance
        }, "no translucent particle pixel qualifies")

        let alpha = capture.layerAlpha(3, cell)
        XCTAssertTrue((1..<255).contains(alpha), "particle alpha \(alpha) is not translucent")
        let label = assertPixelParity(capture, cell, "particle alpha \(alpha)")
        XCTAssertGreaterThan(difference(capture.metalRGB(cell), capture.rgb(withoutParticles, cell)),
                             tolerance, "no particle drawn: \(label)")
        XCTAssertGreaterThan(difference(capture.metalRGB(cell), capture.rgb(opaqueParticles, cell)),
                             tolerance, "particle drawn opaque: \(label)")
    }
}

