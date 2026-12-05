import Foundation
import GamePresentation
import Metal
import MetalKit
import SimulationCore

final class MetalRenderer: NSObject, MTKViewDelegate {
    private let device: MTLDevice
    private var queue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private var materialPipeline: MTLRenderPipelineState?
    private var lightingPipeline: MTLComputePipelineState?
    private var lightingPipelineFailure: String?
    private var didReportLightingFailure = false
    private var samplerState: MTLSamplerState?
    private var lightSamplerState: MTLSamplerState?
    private var materialAtlasTexture: MTLTexture?
    private var hudTexture: MTLTexture?
    private let onFPS: (Double) -> Void
    private let onRenderedChunks: (Int) -> Void
    private let onError: (String) -> Void
    private let onViewport: (FixtureViewport) -> Void
    private let onRasterizeTime: (UInt64) -> Void
    private let onLightMapTime: (UInt64) -> Void
    private let onFrameTime: (UInt64) -> Void
    private let onUpdate: (Double) -> Void
    private var lastDrawableSize: CGSize?
    private var lastRenderedChunks: Int?
    /// Metal HUD component tree root (GameUI). Built lazily on first draw.
    private var gameUI: GameUI?
    /// Called on the main thread after each successful `gameUI.displayList(state:)`
    /// build, so platform hosts can refresh accessibility elements.
    var onDisplayStateDrawn: (() -> Void)?
    private var fpsStart = ProcessInfo.processInfo.systemUptime
    private var frameCount = 0
    private var lastFrameStart: Double?
    var worldBounds: FixtureViewport.CellRange? = nil

    // Resident chunk texture atlas
    private var atlas: ChunkAtlas?
    private var lastAppliedTick: UInt64 = 0
    private var lastSeed: UInt64?
    private var lastLevel: Int?
    private var lastViewportColumns: Int = 0
    private var lastViewportRows: Int = 0

    // Weak reference to GameModel for renderFrame access
    private weak var gameModel: GameModel?

    // Camera interpolation controller (renderer owns interpolation)
    private var cameraController: CameraController?

    // Stored graphics settings (read in draw, set via GraphicsSettingsSink)
    internal var _vsyncEnabled: Bool = true
    internal var _fpsCap: Int = 60

    // Material tile atlas (CPU-side source of truth, generated at startup)
    private let materialAtlas = MaterialAtlas()

    init(device: MTLDevice,
         onFPS: @escaping (Double) -> Void,
         onRenderedChunks: @escaping (Int) -> Void,
         onError: @escaping (String) -> Void,
         onViewport: @escaping (FixtureViewport) -> Void,
         onRasterizeTime: @escaping (UInt64) -> Void,
         onLightMapTime: @escaping (UInt64) -> Void,
         onFrameTime: @escaping (UInt64) -> Void,
         onUpdate: @escaping (Double) -> Void,
         worldBounds: FixtureViewport.CellRange? = nil) {
        self.device = device
        self.worldBounds = worldBounds
        self.onFPS = onFPS
        self.onRenderedChunks = onRenderedChunks
        self.onError = onError
        self.onViewport = onViewport
        self.onRasterizeTime = onRasterizeTime
        self.onLightMapTime = onLightMapTime
        self.onFrameTime = onFrameTime
        self.onUpdate = onUpdate
        super.init()
        do {
            guard let queue = device.makeCommandQueue() else {
                throw RendererError.message("Could not create a Metal command queue.")
            }
            let samplerDesc = MTLSamplerDescriptor()
            samplerDesc.minFilter = .nearest
            samplerDesc.magFilter = .nearest
            samplerDesc.sAddressMode = .clampToEdge
            samplerDesc.tAddressMode = .clampToEdge
            guard let smp = device.makeSamplerState(descriptor: samplerDesc) else {
                throw RendererError.message("Could not create sampler state")
            }
            self.samplerState = smp

            let lightSamplerDesc = MTLSamplerDescriptor()
            lightSamplerDesc.minFilter = .linear
            lightSamplerDesc.magFilter = .linear
            lightSamplerDesc.sAddressMode = .clampToEdge
            lightSamplerDesc.tAddressMode = .clampToEdge
            guard let lightSmp = device.makeSamplerState(descriptor: lightSamplerDesc) else {
                throw RendererError.message("Could not create light sampler state")
            }
            self.lightSamplerState = lightSmp

            // Load material atlas texture from MaterialAtlas
            self.materialAtlasTexture = makeAtlasTexture(from: materialAtlas.pixels, width: 256, height: 256)

            // Main composite pipeline (existing shader)
            let library = try device.makeLibrary(source: Self.shader, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "vertexMain")
            descriptor.fragmentFunction = library.makeFunction(name: "fragmentMain")
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            self.pipeline = try device.makeRenderPipelineState(descriptor: descriptor)

            // Material tile atlas pipeline (same library, materialVertex/materialFragment)
            let atlasDescriptor = MTLRenderPipelineDescriptor()
            atlasDescriptor.vertexFunction = library.makeFunction(name: "materialVertex")
            atlasDescriptor.fragmentFunction = library.makeFunction(name: "materialFragment")
            atlasDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            self.materialPipeline = try device.makeRenderPipelineState(descriptor: atlasDescriptor)

            if let lightingFunction = library.makeFunction(name: "lightingCompute") {
                do {
                    self.lightingPipeline = try device.makeComputePipelineState(function: lightingFunction)
                } catch {
                    let message = "Could not create Metal lighting pipeline; using CPU lighting fallback: \(error.localizedDescription)"
                    self.lightingPipelineFailure = message
                    reportLightingFailureOnce(message)
                }
            } else {
                let message = "Metal lightingCompute function is missing; using CPU lighting fallback."
                self.lightingPipelineFailure = message
                reportLightingFailureOnce(message)
            }

            self.queue = queue
        } catch {
            report("Could not initialize renderer: \(error.localizedDescription)")
        }
    }

    /// Creates an MTLTexture from raw RGBA bytes.
    private func makeAtlasTexture(from pixels: [UInt8], width: Int, height: Int) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false
        )
        descriptor.usage = [.shaderRead]
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height),
                        mipmapLevel: 0, withBytes: pixels,
                        bytesPerRow: width * 4)
        return texture
    }

    @MainActor
    func setGameModel(_ gameModel: GameModel, seed: UInt64) {
        setGameModel(gameModel, seed: seed, graphicsSink: self)
    }

    /// Test seam: injects a fake GraphicsSettingsSink to verify the apply wiring
    /// without asserting on live MTKView state.
    @MainActor
    func setGameModel(_ gameModel: GameModel, seed: UInt64, graphicsSink: GraphicsSettingsSink?) {
        self.gameModel = gameModel
        // Initialize camera controller with run seed for deterministic perlin noise
        let tickInterval = 1.0 / 60.0
        self.cameraController = CameraController(seed: seed, tickInterval: tickInterval)
        // Apply persisted graphics settings (main-thread only; MTKView delegate).
        gameModel.settingsStore.apply(on: graphicsSink)
    }

    /// Main-thread-only graphics setters. Store flags only; `draw(in:)` applies them.
    @MainActor
    func setVsync(_ enabled: Bool) {
        _vsyncEnabled = enabled
    }

    /// Main-thread-only; clamps 30...240 to keep the render loop sane.
    @MainActor
    func setFPSCap(_ cap: Int) {
        _fpsCap = max(30, min(240, cap))
    }

    /// Hit-test dispatch against the Metal HUD component tree.
    /// Returns the action tag of the topmost region containing (x, y) in
    /// display-list logical pixel coordinates, or nil if none.
    /// Called by InputMetalView before falling through to world paint/aim.
    public func hitTest(x: Int, y: Int, view: MTKView) -> DisplayActionTag? {
        // This is always called from AppKit/UIKit on the main thread.
        // Use assumeIsolated to access @MainActor-isolated gameModel.displayState.
        MainActor.assumeIsolated {
            guard var gameUI = gameUI, let gameModel = gameModel else { return nil }
            let list = gameUI.displayList(state: gameModel.displayState ?? DisplayListState.empty)
            // Transform view coordinates (in points) to display-list pixel coordinates.
            // view.bounds is in points; list.width/height are in logical pixels matching
            // view.drawableSize (points * backingScale). The backing scale cancels out:
            // listX = (x * backingScale) * (list.width / (view.bounds.width * backingScale))
            //     = x * list.width / view.bounds.width
            let scaleX = list.width > 0 ? Double(list.width) / view.bounds.width : 1.0
            let scaleY = list.height > 0 ? Double(list.height) / view.bounds.height : 1.0
            let listX = Int(Double(x) * scaleX)
            let listY = Int(Double(y) * scaleY)
            return gameUI.hitTest(x: listX, y: listY)
        }
    }

    /// Hit regions registered during the last HUD display-list build.
    /// Read-only snapshot for platform accessibility overlays.
    func lastHitRegions() -> [HitRegion] {
        gameUI?.hitRegistry.allRegions ?? []
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    @MainActor
    func draw(in view: MTKView) {
        // Apply stored graphics flags (main-thread only; MTKView delegate).
        // vsync on → cap at fpsCap; vsync off → uncap at 120 Hz ceiling.
        view.preferredFramesPerSecond = _vsyncEnabled ? _fpsCap : 120

        // NSLog("[MetalRenderer.draw] called, drawableSize=%fx%f", view.drawableSize.width, view.drawableSize.height)
        let frameStart = ProcessInfo.processInfo.systemUptime

        // Feed per-frame input into the simulation before rendering.
        // This keeps cast/aim input delivery reliable even during event tracking
        // (e.g. right-mouse-drag), where SwiftUI timers in .common mode may stall.
        onUpdate(frameStart)

        // Record frame interval
        let frameIntervalUs: UInt64?
        if let last = lastFrameStart {
            frameIntervalUs = UInt64((frameStart - last) * 1_000_000)
        } else {
            frameIntervalUs = nil
        }
        let deltaTime = lastFrameStart.map { frameStart - $0 } ?? (1.0 / 60.0)
        lastFrameStart = frameStart

        guard let gameModel = gameModel,
              let bundle = gameModel.currentBundle else {
            if let interval = frameIntervalUs { onFrameTime(interval) }
            return
        }

        // Loading screen path: a run start is in progress (GameModel clears
        // loadingProgress on that run's first valid frame). Checked regardless of
        // bundle.renderFrame, which may still be the previous run's frame.
        // Renders through the GPU pipeline (DisplayList → Metal) instead of SwiftUI.
        if gameModel.appScreen == .playing, let loadingProgress = gameModel.loadingProgress {
            drawLoadingScreen(
                in: view,
                loadingProgress: LoadingScreenInput(
                    stage: LoadingScreenInput.Stage(rawValue: loadingProgress.stage.rawValue) ?? .worldGen,
                    current: loadingProgress.current,
                    total: loadingProgress.total,
                    message: loadingProgress.message
                ),
                frameStart: frameStart,
                frameIntervalUs: frameIntervalUs
            )
            return
        }

        // Report drawable size to GameModel every frame (unblocks viewport for HUD sizing).
        let drawableSize = view.drawableSize
        let viewport = FixtureViewport(drawableWidth: Double(drawableSize.width),
                                       drawableHeight: Double(drawableSize.height))
        if let vp = viewport {
            gameModel.updateViewport(columns: vp.columns, rows: vp.rows)
        }

        // HUD-only draw path for screens without a render frame (title, settings, paused, died).
        // bundle.appScreen tells us which screen we're on; we only need the viewport and HUD.
        if bundle.renderFrame == nil {
            // Only draw HUD on non-playing screens. If we're on .playing with no renderFrame,
            // it's a transient state — just return and wait for next frame.
            let isNonPlayingScreen = bundle.seed == 0 || bundle.outcome != .playing
            if isNonPlayingScreen {
                drawHUDOnly(
                    in: view,
                    frameStart: frameStart,
                    frameIntervalUs: frameIntervalUs,
                    deltaTime: deltaTime
                )
                return
            }
            if let interval = frameIntervalUs { onFrameTime(interval) }
            return
        }
        guard let renderFrame = bundle.renderFrame else {
            if let interval = frameIntervalUs { onFrameTime(interval) }
            return
        }

        // Camera interpolation via GamePresentation CameraController
        guard var cameraController = cameraController else { return }
        let renderCamera = cameraController.advance(
            newFrame: renderFrame,
            displayTime: frameStart,
            deltaTime: deltaTime
        )
        self.cameraController = cameraController

        // Use the interpolated camera for both rendering and input, clamping it
        // to the world bounds so edge cells stay aligned with the visible chunks.
        let renderViewportCenter = CellPosition(
            x: Int(renderCamera.position.x.rounded()),
            y: Int(renderCamera.position.y.rounded())
        )
        let currentWorldBounds = bundle.worldBounds ?? worldBounds
        guard let viewport = FixtureViewport(
            drawableWidth: Double(view.drawableSize.width),
            drawableHeight: Double(view.drawableSize.height),
            center: renderViewportCenter,
            longEdgeCells: FixtureViewport.longEdgeCells,
            worldBounds: currentWorldBounds
        ) else {
            if let interval = frameIntervalUs { onFrameTime(interval) }
            return
        }
        let cameraPosition = SIMD2<Float>(
            renderCamera.position.x + Float(viewport.center.x - renderViewportCenter.x),
            renderCamera.position.y + Float(viewport.center.y - renderViewportCenter.y)
        )
        if let inputView = view as? InputMetalViewProtocol {
            inputView.renderViewport = viewport
        }
        // NSLog("[MetalRenderer] viewport: x=%.1f y=%.1f w=%.1f h=%.1f cols=%d rows=%d center=(%d,%d) drawable=(%.0f,%.0f)", viewport.x, viewport.y, viewport.width, viewport.height, viewport.columns, viewport.rows, viewport.center.x, viewport.center.y, view.drawableSize.width, view.drawableSize.height)
        // NSLog("[MetalRenderer] cameraState pos=(%.2f,%.2f) target=(%.2f,%.2f)", cameraState.currentPosition.x, cameraState.currentPosition.y, cameraState.targetPosition.x, cameraState.targetPosition.y)
        // for ls in renderFrame.lightSources {
        //     NSLog("[MetalRenderer] light: id=%llu type=%@ pos=(%d,%d) color=(%.2f,%.2f,%.2f) int=%.2f r=%.1f", ls.id, ls.type.rawValue, ls.position.x, ls.position.y, ls.color.x, ls.color.y, ls.color.z, ls.intensity, ls.radius)
        // }

        if lastDrawableSize != view.drawableSize {
            lastDrawableSize = view.drawableSize
            DispatchQueue.main.async { [onViewport] in onViewport(viewport) }
        }

        // Initialize Metal HUD component tree lazily on first draw.
        if gameUI == nil {
            var ui = GameUI(outputHeight: viewport.rows)
            ui.addChild(HudBar())
            ui.addChild(TitleScreenComponent())
            ui.addChild(SeedEntryComponent())
            ui.addChild(PauseOverlayComponent())
            ui.addChild(SettingsScreenComponent())
            ui.addChild(DeathSummaryComponent())
            gameUI = ui
        }

        guard let queue, let pipeline,
              let drawable = view.currentDrawable,
              let descriptor = view.currentRenderPassDescriptor else { return }

        // Atlas lifecycle: determine if we need a full resync
        let needsFullResync = atlas == nil
            || bundle.tick < lastAppliedTick  // revision gap / replay
            || lastSeed != bundle.seed
            || lastLevel != bundle.level
            || lastViewportColumns != viewport.columns
            || lastViewportRows != viewport.rows

        let textureWidth = viewport.columns
        let textureHeight = viewport.rows
        let textureDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: textureWidth, height: textureHeight, mipmapped: false
        )
        textureDescriptor.usage = [MTLTextureUsage.shaderRead, MTLTextureUsage.shaderWrite]
        guard let materialTexture = device.makeTexture(descriptor: textureDescriptor),
              let lightTexture = device.makeTexture(descriptor: textureDescriptor),
              let hudTexture = device.makeTexture(descriptor: textureDescriptor),
              let buffer = queue.makeCommandBuffer() else {
            report("Could not create Metal frame resources.")
            return
        }

        let camera = RenderCamera(
            position: cameraPosition,
            zoom: renderCamera.zoom,
            columns: viewport.columns,
            rows: viewport.rows,
            longEdgeCells: FixtureViewport.longEdgeCells
        )

        let rasterStart = ProcessInfo.processInfo.systemUptime

        // --- Atlas update / resync ---
        let visibleRegion = viewport.visibleChunks

        if needsFullResync {
            // Full resync: new atlas, rasterize all visible chunks from full snapshot
            atlas = ChunkAtlas(device: device)
            let visibleChunks = bundle.snapshot.fullChunks.filter { visibleRegion.contains($0.position) }
            for chunk in visibleChunks {
                let pixels = FixturePixels.rasterizeChunk(chunk: chunk, frame: renderFrame.tick)
                atlas?.uploadChunk(pixels: pixels, to: chunk.position)
            }
            lastAppliedTick = bundle.tick
            lastSeed = bundle.seed
            lastLevel = bundle.level
            lastViewportColumns = viewport.columns
            lastViewportRows = viewport.rows
        } else if let incremental = bundle.incrementalSnapshot {
            // Incremental update: evict removed and upload dirty via ChunkAtlas.update
            atlas?.update(incremental, frame: renderFrame.tick) { chunk, _ in
                FixturePixels.rasterizeChunk(chunk: chunk, frame: renderFrame.tick)
            }
            // Re-upload shimmer chunks (water, lava, fire, slime, blood, acid, burning pitch/oil)
            // from the snapshot to keep animation playing. Matches FixturePixels per-frame shimmer.
            let snapshot = bundle.snapshot
            for chunk in snapshot.fullChunks where incremental.allKeys.contains(chunk.position) {
                var hasShimmer = false
                for (index, material) in chunk.cells.enumerated() {
                    if FixturePixels.isShimmerMaterial[Int(material.rawValue)] {
                        hasShimmer = true
                        break
                    }
                    if (material == .pitch || material == .oil),
                       chunk.thermalStates[index].isBurning {
                        hasShimmer = true
                        break
                    }
                }
                if hasShimmer {
                    let pixels = FixturePixels.rasterizeChunk(chunk: chunk, frame: renderFrame.tick)
                    atlas?.uploadChunk(pixels: pixels, to: chunk.position)
                }
            }
            // Retain only allKeys ∪ visibleRegion to bound atlas memory
            atlas?.retainOnly(allKeys: incremental.allKeys, visibleRegion: visibleRegion)
            lastAppliedTick = bundle.tick
            lastSeed = bundle.seed
            lastLevel = bundle.level
            lastViewportColumns = viewport.columns
            lastViewportRows = viewport.rows
        } else {
            // incrementalSnapshot == nil but atlas exists: fallback full resync
            atlas = ChunkAtlas(device: device)
            let visibleChunks = bundle.snapshot.fullChunks.filter { visibleRegion.contains($0.position) }
            for chunk in visibleChunks {
                let pixels = FixturePixels.rasterizeChunk(chunk: chunk, frame: renderFrame.tick)
                atlas?.uploadChunk(pixels: pixels, to: chunk.position)
            }
            lastAppliedTick = bundle.tick
            lastSeed = bundle.seed
            lastLevel = bundle.level
            lastViewportColumns = viewport.columns
            lastViewportRows = viewport.rows
        }

        // --- Build material base (background + materials) from atlas CPU pixel buffers ---
        // Matches FixturePixels.rasterize math exactly: uses viewport.center (integer) for parity.
        let pixelCount = textureWidth * textureHeight
        // Seed with the cave background color (matches FixturePixels.rasterize:
        // UInt32(0xff1f140f) little-endian = [0x0f, 0x14, 0x1f, 0xff]).
        // Viewport pixels not covered by a resident chunk stay background, not black.
        var composite = [UInt8](repeating: 0, count: pixelCount * 4)
        for p in 0..<pixelCount {
            composite[p * 4]     = 0x0f
            composite[p * 4 + 1] = 0x14
            composite[p * 4 + 2] = 0x1f
            composite[p * 4 + 3] = 0xff
        }
        let chunkSize = Simulation.chunkWidth
        // Use camera position for projection to match FixturePixels.rasterizeFromRenderFrame
        // and avoid edge misalignment when viewport is clamped.
        let camX = Int(camera.position.x.rounded())
        let camY = Int(camera.position.y.rounded())
        let halfWidth = viewport.columns / 2
        // row 0 = top of viewport; world Y increases upward.
        // Chunk top cell is at worldY = chunk.y * chunkSize + (chunkSize - 1).
        // Viewport y for that cell: viewport.rows / 2 - 1 - worldY + centerY
        // So chunk top-left viewport y = viewport.rows / 2 - 1 - (chunkWorldY + chunkSize - 1) + centerY
        //                          = viewport.rows / 2 - chunkWorldY - chunkSize + centerY
        for chunkPos in visibleRegion.positions {
            guard let chunkPixels = atlas?.pixelBuffer(for: chunkPos) else { continue }
            let chunkWorldX = chunkPos.x * chunkSize
            let chunkWorldY = chunkPos.y * chunkSize
            let dstX_cells = chunkWorldX - camX + halfWidth
            let dstY_cells = viewport.rows / 2 - chunkWorldY - chunkSize + camY

            // Clip in logical cell coordinates
            let srcOriginX_cells = max(0, -dstX_cells)
            let srcOriginY_cells = max(0, -dstY_cells)
            let dstOriginX_cells = max(0, dstX_cells)
            let dstOriginY_cells = max(0, dstY_cells)
            let width_cells = min(chunkSize, chunkSize - srcOriginX_cells, viewport.columns - dstOriginX_cells)
            let height_cells = min(chunkSize, chunkSize - srcOriginY_cells, viewport.rows - dstOriginY_cells)
            guard width_cells > 0, height_cells > 0 else { continue }

            // Chunk pixels are 64x64 RGBA, matching the logical viewport resolution.
            for row in 0..<height_cells {
                let srcOffset = (srcOriginY_cells + row) * chunkSize * 4 + srcOriginX_cells * 4
                let dstOffset = (dstOriginY_cells + row) * textureWidth * 4 + dstOriginX_cells * 4
                let rowByteCount = width_cells * 4
                composite.replaceSubrange(
                    dstOffset..<(dstOffset + rowByteCount),
                    with: chunkPixels[srcOffset..<(srcOffset + rowByteCount)]
                )
            }
        }

        // --- Overlays: execute RenderGraph for all passes ---
        let graph = RenderGraph.defaultGraph
        let layers = graph.execute(
            frame: renderFrame,
            viewport: viewport,
            camera: camera,
            snapshot: bundle.snapshot,
            includeLighting: false
        )
        let lightStart = ProcessInfo.processInfo.systemUptime

        // Composite layer 1 (materials + character + hazard marks) over atlas base.
        // The atlas base and layer 1 materials are computed identically from the same snapshot,
        // so this correctly overlays the character and hazard marks without visual artifacts.
        if layers.count > 1 {
            let layer1 = layers[1]
            for p in 0..<pixelCount {
                let lp = p * 4
                if layer1.pixels[lp + 3] == 255 {
                    composite[p * 4]     = layer1.pixels[lp]
                    composite[p * 4 + 1] = layer1.pixels[lp + 1]
                    composite[p * 4 + 2] = layer1.pixels[lp + 2]
                    composite[p * 4 + 3] = layer1.pixels[lp + 3]
                }
            }
        }

        // Composite overlay layers (use 2..4 projectiles/particles/creatures, 6 UI).
        // Particles (index 3) use source-over alpha blend; projectiles (2) and creatures (4) opaque overwrite.
        for i in 2..<min(layers.count, 5) {
            let layer = layers[i]
            if i == 3 {
                // Particles layer: alpha blend
                for p in 0..<pixelCount {
                    let lp = p * 4
                    let srcA = Int(layer.pixels[lp + 3])
                    if srcA == 0 { continue }
                    if srcA == 255 {
                        composite[p * 4]     = layer.pixels[lp]
                        composite[p * 4 + 1] = layer.pixels[lp + 1]
                        composite[p * 4 + 2] = layer.pixels[lp + 2]
                        composite[p * 4 + 3] = 0xff
                        continue
                    }
                    let inv = 255 - srcA
                    let sr = Int(layer.pixels[lp])
                    let sg = Int(layer.pixels[lp + 1])
                    let sb = Int(layer.pixels[lp + 2])
                    let dr = Int(composite[p * 4])
                    let dg = Int(composite[p * 4 + 1])
                    let db = Int(composite[p * 4 + 2])
                    composite[p * 4]     = UInt8((sr * srcA + dr * inv) / 255)
                    composite[p * 4 + 1] = UInt8((sg * srcA + dg * inv) / 255)
                    composite[p * 4 + 2] = UInt8((sb * srcA + db * inv) / 255)
                    composite[p * 4 + 3] = 0xff
                }
            } else {
                // Projectiles/creatures: opaque overwrite
                for p in 0..<pixelCount {
                    let lp = p * 4
                    if layer.pixels[lp + 3] == 255 {
                        composite[p * 4]     = layer.pixels[lp]
                        composite[p * 4 + 1] = layer.pixels[lp + 1]
                        composite[p * 4 + 2] = layer.pixels[lp + 2]
                        composite[p * 4 + 3] = layer.pixels[lp + 3]
                    }
                }
            }
        }
        // Blast flash overlay (matches RenderGraph.composite: uses camera.position for projection).
        let flashColor = FixturePixels.materialColor(.fire)
        let flashAge = Int(renderFrame.tick) - Int(renderFrame.blastFlash.tick)
        let flashTtl = Int(BlastFlash.maxLifetimeTicks)
        if flashAge >= 0, flashAge < flashTtl, !renderFrame.blastFlash.cells.isEmpty {
            let alpha: UInt8 = UInt8(255 * (flashTtl - flashAge) / flashTtl)
            let inv = 255 - Int(alpha)
            let fr = Int(flashColor & 0xFF)
            let fg = Int((flashColor >> 8) & 0xFF)
            let fb = Int((flashColor >> 16) & 0xFF)
            let shockwaveRadius = Float(flashAge) * 8.0
            let camX = Int(camera.position.x.rounded())
            let camY = Int(camera.position.y.rounded())
            func applyFlash(at x: Int, y: Int) {
                let index = (y * textureWidth + x) * 4
                let existingR = Int(composite[index])
                let existingG = Int(composite[index + 1])
                let existingB = Int(composite[index + 2])
                composite[index]     = UInt8(min(255, fr + existingR * inv / 255))
                composite[index + 1] = UInt8(min(255, fg + existingG * inv / 255))
                composite[index + 2] = UInt8(min(255, fb + existingB * inv / 255))
                composite[index + 3] = 0xff
            }
            for cell in renderFrame.blastFlash.cells {
                let cx = cell.x - camX + viewport.columns / 2
                let cy = viewport.rows / 2 - 1 - cell.y + camY
                guard (0..<viewport.columns).contains(cx), (0..<viewport.rows).contains(cy) else { continue }
                applyFlash(at: cx, y: cy)
                // Shockwave ring
                let rInt = Int(shockwaveRadius.rounded())
                if rInt > 0 {
                    for dy in -rInt...rInt {
                        for dx in -rInt...rInt {
                            let dist = hypot(Float(dx), Float(dy))
                            guard dist <= Float(rInt), dist > Float(rInt - 1) else { continue }
                            let rx = cx + dx, ry = cy + dy
                            guard (0..<viewport.columns).contains(rx), (0..<viewport.rows).contains(ry) else { continue }
                            applyFlash(at: rx, y: ry)
                        }
                    }
                }
            }
        }

        // HUD layer (index 6) — rendered via GameUI component tree to GPU HUD texture.
        // Composited in fragment shader via source-over alpha on texture(2).
        if var gameUI = gameUI, let state = gameModel.displayState {
            let hudList = gameUI.displayList(state: state)
            // Persist the mutated copy so hitRegistry is visible to hitTest/lastHitRegions.
            self.gameUI = gameUI
            onDisplayStateDrawn?()
            let hudPixels = DisplayListRaster.overlay(hudList)
            let drawableHUD = Self.nearestNeighborScale(
                pixels: hudPixels,
                sourceWidth: hudList.width,
                sourceHeight: hudList.height,
                destinationWidth: textureWidth,
                destinationHeight: textureHeight
            )
            drawableHUD.withUnsafeBytes { bytes in
                hudTexture.replace(region: MTLRegionMake2D(0, 0, textureWidth, textureHeight),
                                   mipmapLevel: 0, withBytes: bytes.baseAddress!,
                                   bytesPerRow: textureWidth * 4)
            }
        } else {
            // No HUD state: clear HUD texture to fully transparent.
            let empty = [UInt8](repeating: 0, count: textureWidth * textureHeight * 4)
            empty.withUnsafeBytes { bytes in
                hudTexture.replace(region: MTLRegionMake2D(0, 0, textureWidth, textureHeight),
                                   mipmapLevel: 0, withBytes: bytes.baseAddress!,
                                   bytesPerRow: textureWidth * 4)
            }
        }

        // Upload composited material + overlays to materialTexture
        composite.withUnsafeBytes { bytes in
            materialTexture.replace(region: MTLRegionMake2D(0, 0, textureWidth, textureHeight),
                                    mipmapLevel: 0, withBytes: bytes.baseAddress!,
                                    bytesPerRow: textureWidth * 4)
        }

        // Build only the presentation opacity mask on the CPU; light accumulation
        // runs on Metal and writes the texture sampled by the composite shader.
        let lightingCamera = LightingPass.projectionCamera(for: camera, viewport: viewport)
        let opacity = LightingPass.materialOpacityMask(
            snapshot: bundle.snapshot,
            viewport: viewport,
            camera: lightingCamera
        )
        let opacityDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r32Float,
            width: textureWidth,
            height: textureHeight,
            mipmapped: false
        )
        opacityDescriptor.usage = [.shaderRead]
        var gpuLightingEncoded = false
        if let lightingPipeline {
            if let opacityTexture = device.makeTexture(descriptor: opacityDescriptor) {
                opacity.withUnsafeBytes { bytes in
                    opacityTexture.replace(
                        region: MTLRegionMake2D(0, 0, textureWidth, textureHeight),
                        mipmapLevel: 0,
                        withBytes: bytes.baseAddress!,
                        bytesPerRow: textureWidth * MemoryLayout<Float>.size
                    )
                }
                let packedLights = Self.gpuLights(
                    from: renderFrame.lightSources,
                    camera: lightingCamera,
                    width: textureWidth,
                    height: textureHeight
                )
                let bufferLights = packedLights.isEmpty ? [Self.GPULight.zero] : packedLights
                let lightBuffer = bufferLights.withUnsafeBufferPointer { pointer -> MTLBuffer? in
                    guard let baseAddress = pointer.baseAddress else { return nil }
                    return device.makeBuffer(
                        bytes: baseAddress,
                        length: MemoryLayout<GPULight>.stride * pointer.count,
                        options: .storageModeShared
                    )
                }
                if let lightBuffer {
                    if let encoder = buffer.makeComputeCommandEncoder() {
                        encoder.setComputePipelineState(lightingPipeline)
                        encoder.setTexture(lightTexture, index: 0)
                        encoder.setTexture(opacityTexture, index: 1)
                        encoder.setBuffer(lightBuffer, offset: 0, index: 0)
                        var lightCount = UInt32(packedLights.count)
                        encoder.setBytes(&lightCount, length: MemoryLayout<UInt32>.size, index: 1)
                        let threadgroup = MTLSize(
                            width: lightingPipeline.threadExecutionWidth,
                            height: 4,
                            depth: 1
                        )
                        encoder.dispatchThreads(
                            MTLSize(width: textureWidth, height: textureHeight, depth: 1),
                            threadsPerThreadgroup: threadgroup
                        )
                        encoder.endEncoding()
                        gpuLightingEncoded = true
                    } else {
                        reportLightingFailureOnce("Could not create Metal lighting encoder; using CPU lighting fallback.")
                    }
                } else {
                    reportLightingFailureOnce("Could not create Metal light buffer; using CPU lighting fallback.")
                }
            } else {
                reportLightingFailureOnce("Could not create Metal opacity texture; using CPU lighting fallback.")
            }
        } else {
            reportLightingFailureOnce(
                lightingPipelineFailure ?? "Metal lighting pipeline is unavailable; using CPU lighting fallback."
            )
        }
        if !gpuLightingEncoded {
            let lightPixels = FixturePixels.lightMapFromRenderFrame(
                renderFrame: renderFrame,
                viewport: viewport,
                camera: lightingCamera,
                snapshot: bundle.snapshot
            )
            lightPixels.withUnsafeBytes { bytes in
                lightTexture.replace(
                    region: MTLRegionMake2D(0, 0, textureWidth, textureHeight),
                    mipmapLevel: 0,
                    withBytes: bytes.baseAddress!,
                    bytesPerRow: textureWidth * 4
                )
            }
        }
        let lightEnd = ProcessInfo.processInfo.systemUptime

        // Per-frame telemetry callbacks
        let rasterMicros = UInt64((lightStart - rasterStart) * 1_000_000)
        let lightMicros = UInt64((lightEnd - lightStart) * 1_000_000)
        if let interval = frameIntervalUs { onFrameTime(interval) }
        onRasterizeTime(rasterMicros)
        onLightMapTime(lightMicros)

        // Draw
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: descriptor) else {
            report("Could not create render encoder.")
            return
        }
        encoder.setViewport(MTLViewport(originX: viewport.x, originY: viewport.y,
                                        width: viewport.width, height: viewport.height, znear: 0, zfar: 1))
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(materialTexture, index: 0)
        encoder.setFragmentTexture(lightTexture, index: 1)
        encoder.setFragmentTexture(hudTexture, index: 2)
        if let samplerState {
            encoder.setFragmentSamplerState(samplerState, index: 0)
        }
        if let lightSamplerState {
            encoder.setFragmentSamplerState(lightSamplerState, index: 1)
        }
        var ambient: Float = 0.15
        encoder.setFragmentBytes(&ambient, length: MemoryLayout<Float>.size, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.addCompletedHandler { [onError] completed in
            if let error = completed.error {
                DispatchQueue.main.async { onError("Metal frame failed: \(error.localizedDescription)") }
            }
        }
        buffer.commit()

        // Report rendered chunks from atlas (visible chunks that have textures)
        let renderedChunks = atlas?.positions.intersection(visibleRegion.positions).count ?? 0
        if lastRenderedChunks != renderedChunks {
            lastRenderedChunks = renderedChunks
            DispatchQueue.main.async { [onRenderedChunks] in onRenderedChunks(renderedChunks) }
        }
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = now - fpsStart
        if elapsed > 2 {
            fpsStart = now
            frameCount = 0
        } else {
            frameCount += 1
            if elapsed >= 1 {
                let fps = Double(frameCount) / elapsed
                fpsStart = now
                frameCount = 0
                DispatchQueue.main.async { [onFPS] in onFPS(fps) }
            }
        }
    }

    /// Renders the loading screen through the Metal pipeline.
    /// Creates a synthetic RenderFrame, runs UIPass with the loading screen input,
    /// uploads the result to `materialTexture`, and draws with ambient=1.0
    /// (light texture contributes zero). No atlas or light map needed.
    private func drawLoadingScreen(
        in view: MTKView,
        loadingProgress: LoadingScreenInput,
        frameStart: Double,
        frameIntervalUs: UInt64?
    ) {
        guard let drawable = view.currentDrawable,
              let queue = queue,
              let commandBuffer = queue.makeCommandBuffer() else { return }

        // Synthetic viewport matching the drawable size
        guard let viewport = FixtureViewport(drawableWidth: Double(drawable.texture.width),
                                             drawableHeight: Double(drawable.texture.height)) else { return }

        // Synthetic frame: no world content, just valid viewport/camera for projection math
        let syntheticFrame = RenderFrame(
            materialDirtyRects: [],
            creatures: [],
            particleEmitters: [],
            lightSources: [],
            camera: CameraData(targetCenter: SIMD2<Float>(0, 0), zoom: 1.0),
            tick: 0
        )

        // Render the loading screen through UIPass
        let uiPass = UIPass(loadingProgress: loadingProgress)
        let graph = RenderGraph(passes: [uiPass])
        let outputs = graph.execute(frame: syntheticFrame, viewport: viewport, camera: nil, snapshot: nil)
        let layerOutput = outputs.first ?? LayerOutput(
            pixels: [UInt8](repeating: 0, count: viewport.columns * viewport.rows * 4),
            renderedChunks: 0,
            drawCalls: 0
        )

        let textureWidth = viewport.columns
        let textureHeight = viewport.rows
        let pixelCount = textureWidth * textureHeight
        guard layerOutput.pixels.count >= pixelCount * 4 else { return }

        // Create material and light textures at logical viewport size; Metal scales them.
        let textureDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: textureWidth, height: textureHeight, mipmapped: false
        )
        textureDescriptor.usage = [MTLTextureUsage.shaderRead]
        guard let materialTexture = device.makeTexture(descriptor: textureDescriptor),
              let lightTexture = device.makeTexture(descriptor: textureDescriptor),
              let hudTexture = device.makeTexture(descriptor: textureDescriptor) else { return }

        // Build render descriptor for a full-screen quad
        guard let descriptor = view.currentRenderPassDescriptor else { return }
        descriptor.colorAttachments[0].texture = drawable.texture
        descriptor.colorAttachments[0].loadAction = .clear
        descriptor.colorAttachments[0].storeAction = .store
        descriptor.colorAttachments[0].clearColor = MTLClearColor(
            red: 0, green: 0, blue: 0, alpha: 1
        )

        // Upload loading screen pixels to materialTexture
        layerOutput.pixels.withUnsafeBytes { bytes in
            materialTexture.replace(region: MTLRegionMake2D(0, 0, textureWidth, textureHeight),
                                    mipmapLevel: 0, withBytes: bytes.baseAddress!,
                                    bytesPerRow: textureWidth * 4)
        }

        // Black light texture (contributes zero in fragment shader)
        let blackPixels = [UInt8](repeating: 0, count: pixelCount * 4)
        blackPixels.withUnsafeBytes { bytes in
            lightTexture.replace(region: MTLRegionMake2D(0, 0, textureWidth, textureHeight),
                                 mipmapLevel: 0, withBytes: bytes.baseAddress!,
                                 bytesPerRow: textureWidth * 4)
        }

        // Transparent hud texture (no HUD during loading; ambient=1.0 masks it)
        let transparentPixels = [UInt8](repeating: 0, count: pixelCount * 4)
        transparentPixels.withUnsafeBytes { bytes in
            hudTexture.replace(region: MTLRegionMake2D(0, 0, textureWidth, textureHeight),
                               mipmapLevel: 0, withBytes: bytes.baseAddress!,
                               bytesPerRow: textureWidth * 4)
        }

        // Per-frame telemetry callbacks
        if let interval = frameIntervalUs { onFrameTime(interval) }

        // Draw: ambient=1.0 so fragment shader output = base.rgb * 1.0 + 0.0 = loading pixels
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor),
              let pipeline = pipeline else {
            report("Could not create render encoder or pipeline.")
            return
        }
        encoder.setViewport(MTLViewport(originX: viewport.x, originY: viewport.y,
                                        width: viewport.width, height: viewport.height, znear: 0, zfar: 1))
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(materialTexture, index: 0)
        encoder.setFragmentTexture(lightTexture, index: 1)
        encoder.setFragmentTexture(hudTexture, index: 2)
        if let samplerState {
            encoder.setFragmentSamplerState(samplerState, index: 0)
        }
        if let lightSamplerState {
            encoder.setFragmentSamplerState(lightSamplerState, index: 1)
        }
        var ambient: Float = 1.0
        encoder.setFragmentBytes(&ambient, length: MemoryLayout<Float>.size, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.addCompletedHandler { [onError] (completed: MTLCommandBuffer) in
            if let error = completed.error {
                DispatchQueue.main.async { onError("Metal frame failed: \(error.localizedDescription)") }
            }
        }
        commandBuffer.commit()
    }

    /// HUD-only draw path for screens without a world render frame (title, settings, paused, died).
    /// Builds a FixtureViewport from the drawable, constructs/refreshes gameUI, rasterizes the
    /// display list, uploads hudTexture, clears material/light textures, and draws with ambient=1.0.
    @MainActor
    private func drawHUDOnly(
        in view: MTKView,
        frameStart: Double,
        frameIntervalUs: UInt64?,
        deltaTime: Double
    ) {
        guard let drawable = view.currentDrawable,
              let queue = queue,
              let commandBuffer = queue.makeCommandBuffer(),
              let gameModel = gameModel,
              let state = gameModel.displayState else { return }

        // Viewport from drawable size
        guard let viewport = FixtureViewport(drawableWidth: Double(drawable.texture.width),
                                             drawableHeight: Double(drawable.texture.height)) else { return }

        // Build or refresh GameUI component tree for HUD rendering
        if gameUI == nil {
            var ui = GameUI(outputHeight: viewport.rows)
            ui.addChild(HudBar())
            ui.addChild(TitleScreenComponent())
            ui.addChild(SeedEntryComponent())
            ui.addChild(PauseOverlayComponent())
            ui.addChild(SettingsScreenComponent())
            ui.addChild(DeathSummaryComponent())
            gameUI = ui
        } else if lastViewportColumns != viewport.columns || lastViewportRows != viewport.rows {
            var ui = GameUI(outputHeight: viewport.rows)
            ui.addChild(HudBar())
            ui.addChild(TitleScreenComponent())
            ui.addChild(SeedEntryComponent())
            ui.addChild(PauseOverlayComponent())
            ui.addChild(SettingsScreenComponent())
            ui.addChild(DeathSummaryComponent())
            gameUI = ui
        }

        // Rasterize HUD overlay
        let rasterStart = CFAbsoluteTimeGetCurrent()
        if var gameUI = gameUI {
            let displayList = gameUI.displayList(state: state)
            self.gameUI = gameUI
            onDisplayStateDrawn?()
            let hudRaster = DisplayListRaster.overlay(displayList)
            let rasterTimeUs = UInt64((CFAbsoluteTimeGetCurrent() - rasterStart) * 1_000_000)
            onRasterizeTime(rasterTimeUs)

            // Create or reuse textures at logical viewport size
            let textureWidth = viewport.columns
            let textureHeight = viewport.rows
            let pixelCount = textureWidth * textureHeight

            // Recreate textures only if viewport size changed
            if hudTexture == nil || lastViewportColumns != textureWidth || lastViewportRows != textureHeight {
                let textureDescriptor = MTLTextureDescriptor.texture2DDescriptor(
                    pixelFormat: .rgba8Unorm, width: textureWidth, height: textureHeight, mipmapped: false
                )
                textureDescriptor.usage = [MTLTextureUsage.shaderRead]
                self.hudTexture = device.makeTexture(descriptor: textureDescriptor)
                // Material/light textures are only needed for the composite shader; create them once
                let materialLightDescriptor = MTLTextureDescriptor.texture2DDescriptor(
                    pixelFormat: .rgba8Unorm, width: textureWidth, height: textureHeight, mipmapped: false
                )
                materialLightDescriptor.usage = [MTLTextureUsage.shaderRead]
                // We'll create these lazily if nil, but we need them every frame for the shader
                // Just create new ones if size changed
            }

            guard let hudTexture = hudTexture else { return }

            // Create material/light textures for this frame (they're cleared anyway)
            let textureDescriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba8Unorm, width: textureWidth, height: textureHeight, mipmapped: false
            )
            textureDescriptor.usage = [MTLTextureUsage.shaderRead]
            guard let materialTexture = device.makeTexture(descriptor: textureDescriptor),
                  let lightTexture = device.makeTexture(descriptor: textureDescriptor) else { return }

            // Rescale HUD raster to match texture dimensions (like world path does)
            let drawableHUD = Self.nearestNeighborScale(
                pixels: hudRaster,
                sourceWidth: displayList.width,
                sourceHeight: displayList.height,
                destinationWidth: textureWidth,
                destinationHeight: textureHeight
            )

            // Clear material and light textures (black/transparent)
            let clearPixels = [UInt8](repeating: 0, count: pixelCount * 4)
            clearPixels.withUnsafeBytes { bytes in
                if let base = bytes.baseAddress {
                    materialTexture.replace(region: MTLRegionMake2D(0, 0, textureWidth, textureHeight),
                                            mipmapLevel: 0, withBytes: base,
                                            bytesPerRow: textureWidth * 4)
                    lightTexture.replace(region: MTLRegionMake2D(0, 0, textureWidth, textureHeight),
                                         mipmapLevel: 0, withBytes: base,
                                         bytesPerRow: textureWidth * 4)
                }
            }

            // Upload rescaled HUD raster to hudTexture
            guard drawableHUD.count >= pixelCount * 4 else { return }
            drawableHUD.withUnsafeBytes { bytes in
                if let base = bytes.baseAddress {
                    hudTexture.replace(region: MTLRegionMake2D(0, 0, textureWidth, textureHeight),
                                       mipmapLevel: 0, withBytes: base,
                                       bytesPerRow: textureWidth * 4)
                }
            }

            // Latch viewport dimensions so we don't rebuild GameUI unnecessarily
            lastViewportColumns = textureWidth
            lastViewportRows = textureHeight

            // Build render descriptor
            guard let descriptor = view.currentRenderPassDescriptor else { return }
            descriptor.colorAttachments[0].texture = drawable.texture
            descriptor.colorAttachments[0].loadAction = .clear
            descriptor.colorAttachments[0].storeAction = .store
            descriptor.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)

            // Per-frame telemetry callbacks
            if let interval = frameIntervalUs { onFrameTime(interval) }

            // Draw: ambient=1.0 so fragment shader output = base.rgb * 1.0 + 0.0 = HUD pixels
            guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor),
                  let pipeline = pipeline else {
                report("Could not create render encoder or pipeline.")
                return
            }
            encoder.setViewport(MTLViewport(originX: viewport.x, originY: viewport.y,
                                            width: viewport.width, height: viewport.height, znear: 0, zfar: 1))
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentTexture(materialTexture, index: 0)
            encoder.setFragmentTexture(lightTexture, index: 1)
            encoder.setFragmentTexture(hudTexture, index: 2)
            if let samplerState {
                encoder.setFragmentSamplerState(samplerState, index: 0)
            }
            if let lightSamplerState {
                encoder.setFragmentSamplerState(lightSamplerState, index: 1)
            }
            var ambient: Float = 1.0
            encoder.setFragmentBytes(&ambient, length: MemoryLayout<Float>.size, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            commandBuffer.present(drawable)
            commandBuffer.addCompletedHandler { [onError] (completed: MTLCommandBuffer) in
                if let error = completed.error {
                    DispatchQueue.main.async { onError("Metal frame failed: \(error.localizedDescription)") }
                }
            }
            commandBuffer.commit()
        }
    }

    private func report(_ message: String) {
        NSLog("%@", message)
        DispatchQueue.main.async { [onError] in onError(message) }
    }

    private func reportLightingFailureOnce(_ message: String) {
        guard !didReportLightingFailure else { return }
        didReportLightingFailure = true
        report(message)
    }

    static func sourcePixelIndex(
        x: Int,
        y: Int,
        sourceWidth: Int,
        sourceHeight: Int,
        destinationWidth: Int,
        destinationHeight: Int
    ) -> Int {
        let sourceX = min(sourceWidth - 1, x * sourceWidth / destinationWidth)
        let sourceY = min(sourceHeight - 1, y * sourceHeight / destinationHeight)
        return sourceY * sourceWidth + sourceX
    }

    static func nearestNeighborScale(
        pixels: [UInt8],
        sourceWidth: Int,
        sourceHeight: Int,
        destinationWidth: Int,
        destinationHeight: Int
    ) -> [UInt8] {
        precondition(sourceWidth > 0 && sourceHeight > 0)
        precondition(destinationWidth > 0 && destinationHeight > 0)
        precondition(pixels.count == sourceWidth * sourceHeight * 4)

        var output = [UInt8](repeating: 0, count: destinationWidth * destinationHeight * 4)
        for y in 0..<destinationHeight {
            for x in 0..<destinationWidth {
                let sourceOffset = sourcePixelIndex(
                    x: x,
                    y: y,
                    sourceWidth: sourceWidth,
                    sourceHeight: sourceHeight,
                    destinationWidth: destinationWidth,
                    destinationHeight: destinationHeight
                ) * 4
                let destinationOffset = (y * destinationWidth + x) * 4
                output[destinationOffset] = pixels[sourceOffset]
                output[destinationOffset + 1] = pixels[sourceOffset + 1]
                output[destinationOffset + 2] = pixels[sourceOffset + 2]
                output[destinationOffset + 3] = pixels[sourceOffset + 3]
            }
        }
        return output
    }

    private struct GPULight {
        var positionRadius: SIMD4<Float>
        var colorIntensity: SIMD4<Float>
        var padding: SIMD4<Float>

        static let zero = GPULight(positionRadius: .zero, colorIntensity: .zero, padding: .zero)
    }

    private static func gpuLights(
        from sources: [RenderLightSource],
        camera: RenderCamera,
        width: Int,
        height: Int
    ) -> [GPULight] {
        sources.compactMap { source in
            guard !source.type.isAmbient,
                  source.radius.isFinite, source.radius > 0,
                  source.intensity.isFinite, source.intensity > 0,
                  source.color.x.isFinite, source.color.y.isFinite, source.color.z.isFinite else { return nil }
            let x = Int(Double(source.position.x) - Double(camera.position.x)) + width / 2
            let y = height / 2 - 1 - Int(Double(source.position.y) - Double(camera.position.y))
            return GPULight(
                positionRadius: SIMD4<Float>(
                    Float(x),
                    Float(y),
                    min(source.radius, hypot(Float(width), Float(height))),
                    source.castsOcclusion ? 1 : 0
                ),
                colorIntensity: SIMD4<Float>(
                    source.color.x,
                    source.color.y,
                    source.color.z,
                    source.intensity
                ),
                padding: .zero
            )
        }
    }

    private enum RendererError: LocalizedError {
        case message(String)
        var errorDescription: String? {
            switch self { case .message(let message): return message }
        }
    }

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct VertexOut { float4 position [[position]]; float2 uv; };
    vertex VertexOut vertexMain(uint id [[vertex_id]]) {
        float2 positions[] = { float2(-1, -1), float2(3, -1), float2(-1, 3) };
        float2 uvs[] = { float2(0, 1), float2(2, 1), float2(0, -1) };
        return { float4(positions[id], 0, 1), uvs[id] };
    }
    fragment float4 fragmentMain(VertexOut in [[stage_in]],
                                  texture2d<float> image [[texture(0)]],
                                  texture2d<float> light [[texture(1)]],
                                  texture2d<float> hud [[texture(2)]],
                                  constant float &ambient [[buffer(0)]],
                                  sampler smp [[sampler(0)]],
                                  sampler lightSmp [[sampler(1)]]) {
        float4 base = image.sample(smp, in.uv);
        float4 lightColor = light.sample(lightSmp, in.uv);
        float4 hudColor = hud.sample(smp, in.uv);
        // Composite: base * ambient + light, then source-over blend HUD alpha
        float3 baseLight = base.rgb * ambient + lightColor.rgb;
        float3 outColor = mix(baseLight, hudColor.rgb, hudColor.a);
        return float4(clamp(outColor, 0.0, 1.0), 1.0);
    }

    struct GPULight {
        float4 positionRadius;
        float4 colorIntensity;
        float4 padding;
    };
    kernel void lightingCompute(
        texture2d<float, access::write> output [[texture(0)]],
        texture2d<float, access::read> opacity [[texture(1)]],
        constant GPULight *lights [[buffer(0)]],
        constant uint &lightCount [[buffer(1)]],
        uint2 position [[thread_position_in_grid]]
    ) {
        if (position.x >= output.get_width() || position.y >= output.get_height()) {
            return;
        }
        float3 accumulated = float3(0.0);
        float2 target = float2(position);
        for (uint lightIndex = 0; lightIndex < lightCount; ++lightIndex) {
            GPULight light = lights[lightIndex];
            float2 origin = light.positionRadius.xy;
            float2 delta = target - origin;
            float distanceSquared = dot(delta, delta);
            float radius = light.positionRadius.z;
            float outerRadius = radius * 2.0;
            if (distanceSquared >= outerRadius * outerRadius) {
                continue;
            }

            float transmission = 1.0;
            if (light.positionRadius.w > 0.5) {
                int steps = int(ceil(sqrt(distanceSquared)));
                int2 previous = int2(round(origin));
                for (int step = 1; step < steps; ++step) {
                    float fraction = float(step) / float(steps);
                    int2 cell = int2(round(mix(origin, target, fraction)));
                    if (all(cell == previous)) {
                        continue;
                    }
                    previous = cell;
                    if (cell.x < 0 || cell.y < 0 ||
                        cell.x >= int(opacity.get_width()) || cell.y >= int(opacity.get_height())) {
                        continue;
                    }
                    float cellOpacity = opacity.read(uint2(cell)).r;
                    if (cellOpacity >= 1.0) {
                        transmission = 0.0;
                        break;
                    }
                    transmission *= 1.0 - cellOpacity;
                    if (transmission < 0.001) {
                        transmission = 0.0;
                        break;
                    }
                }
            }
            float falloff = 1.0;
            if (distanceSquared > radius * radius) {
                float normalizedDistance = (sqrt(distanceSquared) - radius) / radius;
                float smoothstep = normalizedDistance * normalizedDistance *
                    (3.0 - 2.0 * normalizedDistance);
                falloff = 1.0 - smoothstep;
            }
            accumulated += light.colorIntensity.rgb *
                (light.colorIntensity.a * falloff * transmission);
        }
        float3 color = clamp(accumulated, 0.0, 1.0);
        float alpha = any(color > 0.0) ? 1.0 : 0.0;
        output.write(float4(color, alpha), position);
    }

    // Material tile atlas shaders
    struct MaterialVertexOut { float4 position [[position]]; float2 uv; };
    vertex MaterialVertexOut materialVertex(uint id [[vertex_id]]) {
        float2 positions[] = { float2(-1, -1), float2(3, -1), float2(-1, 3) };
        float2 uvs[] = { float2(0, 1), float2(2, 1), float2(0, -1) };
        return { float4(positions[id], 0, 1), uvs[id] };
    }
    fragment float4 materialFragment(
        MaterialVertexOut in [[stage_in]],
        texture2d<float> atlas [[texture(0)]],
        texture2d<ushort> materialID [[texture(1)]],
        constant uint &tick [[buffer(0)]],
        constant float3 &biomeTint [[buffer(1)]],
        constant float2 &atlasSize [[buffer(2)]],
        constant float2 &worldToAtlas [[buffer(3)]],
        constant float2 &viewportSize [[buffer(4)]],
        sampler smp [[sampler(0)]]
    ) {
        float2 screenPos = (in.position.xy + 1.0) * 0.5 * viewportSize;
        ushort2 texCoord = ushort2(screenPos);
        ushort matID = materialID.read(texCoord).x;
        float row = float(matID);
        bool isAnimated = (matID == 3 || matID == 4 || matID == 7 || matID == 8 ||
                           matID == 9 || matID == 10 || matID == 11 || matID == 15);
        uint frame = isAnimated ? (tick / 8) % 8 : 0;
        float2 cellUV = fract(in.uv);
        float atlasU = (float(frame) * 16.0 + cellUV.x * 16.0 + 0.5) / atlasSize.x;
        float atlasV = (row * 16.0 + cellUV.y * 16.0 + 0.5) / atlasSize.y;
        float4 base = atlas.sample(smp, float2(atlasU, atlasV));
        float3 tinted = base.rgb * biomeTint;
        return float4(clamp(tinted, 0.0, 1.0), 1.0);
    }
    """
    // Source-over alpha blend for particle layer: dst = (src * srcA + dst * (255 - srcA)) / 255.
    // srcAlpha is layer.pixels[p*4+3]. All math in integer domain for determinism.
    // Duplicate of RenderGraph.composite's helper (not shared across modules).
    private static func blendParticleLayerOver(
        _ dst: inout [UInt8],
        layer: LayerOutput,
        pixelCount: Int
    ) {
        for p in 0..<pixelCount {
            let srcA = Int(layer.pixels[p * 4 + 3])
            if srcA == 0 { continue }
            if srcA == 255 {
                // Opaque fast path
                dst[p * 4]     = layer.pixels[p * 4]
                dst[p * 4 + 1] = layer.pixels[p * 4 + 1]
                dst[p * 4 + 2] = layer.pixels[p * 4 + 2]
                dst[p * 4 + 3] = 0xFF
                continue
            }
            let inv = 255 - srcA
            let sr = Int(layer.pixels[p * 4])
            let sg = Int(layer.pixels[p * 4 + 1])
            let sb = Int(layer.pixels[p * 4 + 2])
            let dr = Int(dst[p * 4])
            let dg = Int(dst[p * 4 + 1])
            let db = Int(dst[p * 4 + 2])
            dst[p * 4]     = UInt8((sr * srcA + dr * inv) / 255)
            dst[p * 4 + 1] = UInt8((sg * srcA + dg * inv) / 255)
            dst[p * 4 + 2] = UInt8((sb * srcA + db * inv) / 255)
            dst[p * 4 + 3] = 0xFF
        }
    }
}

// MARK: - GraphicsSettingsSink

@MainActor
extension MetalRenderer: GraphicsSettingsSink {}
