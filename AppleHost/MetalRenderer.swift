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
    private var samplerState: MTLSamplerState?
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
            samplerDesc.minFilter = .linear
            samplerDesc.magFilter = .linear
            samplerDesc.sAddressMode = .clampToEdge
            samplerDesc.tAddressMode = .clampToEdge
            guard let smp = device.makeSamplerState(descriptor: samplerDesc) else {
                throw RendererError.message("Could not create sampler state")
            }
            self.samplerState = smp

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
    public func hitTest(x: Int, y: Int) -> DisplayActionTag? {
        guard let gameUI = gameUI else { return nil }
        return gameUI.hitTest(x: x, y: y)
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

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

        // Loading screen path: no render frame yet, but loading progress is active.
        // Renders through the GPU pipeline (DisplayList → Metal) instead of SwiftUI.
        if bundle.renderFrame == nil, let loadingProgress = gameModel.loadingProgress {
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

        // Build the render-sourced viewport for input mapping. It uses the
        // interpolated render camera center (integer-rounded) and no world
        // bounds, so input hits exactly what is drawn. Delivered synchronously
        // to the input view each frame; the view keeps the latest value.
        let renderViewportCenter = CellPosition(
            x: Int(renderCamera.position.x.rounded()),
            y: Int(renderCamera.position.y.rounded())
        )
        guard let renderViewport = FixtureViewport(
            drawableWidth: Double(view.drawableSize.width),
            drawableHeight: Double(view.drawableSize.height),
            center: renderViewportCenter,
            longEdgeCells: FixtureViewport.longEdgeCells,
            worldBounds: nil
        ) else {
            if let interval = frameIntervalUs { onFrameTime(interval) }
            return
        }
        if let inputView = view as? InputMetalViewProtocol {
            inputView.renderViewport = renderViewport
        }

        // Use integer camera target for viewport (bounds clamping)
        let cameraCenter = CellPosition(
            x: Int(renderFrame.camera.targetCenter.x.rounded()),
            y: Int(renderFrame.camera.targetCenter.y.rounded())
        )
        guard let viewport = FixtureViewport(
            drawableWidth: Double(view.drawableSize.width),
            drawableHeight: Double(view.drawableSize.height),
            center: cameraCenter,
            longEdgeCells: FixtureViewport.longEdgeCells,
            worldBounds: worldBounds
        ) else {
            if let interval = frameIntervalUs { onFrameTime(interval) }
            return
        }
        // NSLog("[MetalRenderer] viewport: x=%.1f y=%.1f w=%.1f h=%.1f cols=%d rows=%d center=(%d,%d) drawable=(%.0f,%.0f) cameraCenter=(%d,%d)", viewport.x, viewport.y, viewport.width, viewport.height, viewport.columns, viewport.rows, viewport.center.x, viewport.center.y, view.drawableSize.width, view.drawableSize.height, cameraCenter.x, cameraCenter.y)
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
            gameUI = GameUI(outputHeight: viewport.rows)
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

        let textureWidth = Int(viewport.width)
        let textureHeight = Int(viewport.height)
        let textureDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: textureWidth, height: textureHeight, mipmapped: false
        )
        textureDescriptor.usage = [.shaderRead]
        guard let materialTexture = device.makeTexture(descriptor: textureDescriptor),
              let lightTexture = device.makeTexture(descriptor: textureDescriptor),
              let hudTexture = device.makeTexture(descriptor: textureDescriptor),
              let buffer = queue.makeCommandBuffer() else {
            report("Could not create Metal frame resources.")
            return
        }

        let camera = RenderCamera(
            position: renderCamera.position,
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
        let scale = viewport.scale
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

            // Convert to drawable pixel coordinates
            let dstOriginX_drawable = Int(Double(dstOriginX_cells) * scale)
            let dstOriginY_drawable = Int(Double(dstOriginY_cells) * scale)
            let width_drawable = Int(Double(width_cells) * scale)
            let height_drawable = Int(Double(height_cells) * scale)
            guard width_drawable > 0, height_drawable > 0 else { continue }

            // CPU blit: chunkPixels is 64x64 RGBA top-to-bottom (row 0 = top of chunk).
            // Source coordinates are in logical cells; destination in drawable pixels.
            // Upscale by nearest-neighbor: each source cell maps to scale×scale destination pixels.
            for dstRow_drawable in 0..<height_drawable {
                let srcRow_cells = srcOriginY_cells + Int(Double(dstRow_drawable) / scale)
                guard srcRow_cells >= 0, srcRow_cells < chunkSize else { continue }
                let srcOffset = srcRow_cells * chunkSize * 4 + srcOriginX_cells * 4
                let dstOffset = (dstOriginY_drawable + dstRow_drawable) * textureWidth * 4 + dstOriginX_drawable * 4
                for dstCol_drawable in 0..<width_drawable {
                    let srcCol_cells = srcOriginX_cells + Int(Double(dstCol_drawable) / scale)
                    guard srcCol_cells >= 0, srcCol_cells < chunkSize else { continue }
                    let srcIndex = srcOffset + srcCol_cells * 4
                    let dstIndex = dstOffset + dstCol_drawable * 4
                    composite[dstIndex]     = chunkPixels[srcIndex]
                    composite[dstIndex + 1] = chunkPixels[srcIndex + 1]
                    composite[dstIndex + 2] = chunkPixels[srcIndex + 2]
                    composite[dstIndex + 3] = chunkPixels[srcIndex + 3]
                }
            }
        }

        // --- Overlays: execute RenderGraph for all passes ---
        let graph = RenderGraph.defaultGraph
        let layers = graph.execute(
            frame: renderFrame,
            viewport: viewport,
            camera: camera,
            snapshot: bundle.snapshot
        )
        let lightStart = ProcessInfo.processInfo.systemUptime

        // Composite layer 1 (materials + character + hazard marks) over atlas base.
        // The atlas base and layer 1 materials are computed identically from the same snapshot,
        // so this correctly overlays the character and hazard marks without visual artifacts.
        // Layer pixels are at logical resolution (viewport.columns × viewport.rows); scale to drawable pixels.
        let logicalPixelCount = viewport.columns * viewport.rows
        if layers.count > 1 {
            let layer1 = layers[1]
            for p in 0..<pixelCount {
                // Map drawable pixel index p to logical cell index lp
                let lp = Int(Double(p) / scale)
                guard lp < logicalPixelCount else { continue }
                if layer1.pixels[lp * 4 + 3] == 255 {
                    composite[p * 4]     = layer1.pixels[lp * 4]
                    composite[p * 4 + 1] = layer1.pixels[lp * 4 + 1]
                    composite[p * 4 + 2] = layer1.pixels[lp * 4 + 2]
                    composite[p * 4 + 3] = layer1.pixels[lp * 4 + 3]
                }
            }
        }

        // Composite overlay layers (use 2..4 projectiles/particles/creatures, 6 UI).
        // Particles (index 3) use source-over alpha blend; projectiles (2) and creatures (4) opaque overwrite.
        // Layer pixels at logical resolution; scale to drawable pixel count.
        for i in 2..<min(layers.count, 5) {
            let layer = layers[i]
            if i == 3 {
                // Particles layer: alpha blend (scaled to drawable pixels)
                for p in 0..<pixelCount {
                    let lp = Int(Double(p) / scale)
                    guard lp < logicalPixelCount else { continue }
                    let srcA = Int(layer.pixels[lp * 4 + 3])
                    if srcA == 0 { continue }
                    if srcA == 255 {
                        composite[p * 4]     = layer.pixels[lp * 4]
                        composite[p * 4 + 1] = layer.pixels[lp * 4 + 1]
                        composite[p * 4 + 2] = layer.pixels[lp * 4 + 2]
                        composite[p * 4 + 3] = 0xff
                        continue
                    }
                    let inv = 255 - srcA
                    let sr = Int(layer.pixels[lp * 4])
                    let sg = Int(layer.pixels[lp * 4 + 1])
                    let sb = Int(layer.pixels[lp * 4 + 2])
                    let dr = Int(composite[p * 4])
                    let dg = Int(composite[p * 4 + 1])
                    let db = Int(composite[p * 4 + 2])
                    composite[p * 4]     = UInt8((sr * srcA + dr * inv) / 255)
                    composite[p * 4 + 1] = UInt8((sg * srcA + dg * inv) / 255)
                    composite[p * 4 + 2] = UInt8((sb * srcA + db * inv) / 255)
                    composite[p * 4 + 3] = 0xff
                }
            } else {
                // Projectiles/creatures: opaque overwrite (scaled to drawable pixels)
                for p in 0..<pixelCount {
                    let lp = Int(Double(p) / scale)
                    guard lp < logicalPixelCount else { continue }
                    if layer.pixels[lp * 4 + 3] == 255 {
                        composite[p * 4]     = layer.pixels[lp * 4]
                        composite[p * 4 + 1] = layer.pixels[lp * 4 + 1]
                        composite[p * 4 + 2] = layer.pixels[lp * 4 + 2]
                        composite[p * 4 + 3] = layer.pixels[lp * 4 + 3]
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
            for cell in renderFrame.blastFlash.cells {
                let cx = cell.x - camX + viewport.columns / 2
                let cy = viewport.rows / 2 - 1 - cell.y + camY
                guard (0..<viewport.columns).contains(cx), (0..<viewport.rows).contains(cy) else { continue }
                let index = cy * viewport.columns + cx
                let existingR = Int(composite[index * 4])
                let existingG = Int(composite[index * 4 + 1])
                let existingB = Int(composite[index * 4 + 2])
                composite[index * 4]     = UInt8(min(255, fr + existingR * inv / 255))
                composite[index * 4 + 1] = UInt8(min(255, fg + existingG * inv / 255))
                composite[index * 4 + 2] = UInt8(min(255, fb + existingB * inv / 255))
                composite[index * 4 + 3] = 0xff
                // Shockwave ring
                let rInt = Int(shockwaveRadius.rounded())
                if rInt > 0 {
                    for dy in -rInt...rInt {
                        for dx in -rInt...rInt {
                            let dist = hypot(Float(dx), Float(dy))
                            guard dist <= Float(rInt), dist > Float(rInt - 1) else { continue }
                            let rx = cx + dx, ry = cy + dy
                            guard (0..<viewport.columns).contains(rx), (0..<viewport.rows).contains(ry) else { continue }
                            let rindex = ry * viewport.columns + rx
                            let reR = Int(composite[rindex * 4])
                            let reG = Int(composite[rindex * 4 + 1])
                            let reB = Int(composite[rindex * 4 + 2])
                            composite[rindex * 4]     = UInt8(min(255, fr + reR * inv / 255))
                            composite[rindex * 4 + 1] = UInt8(min(255, fg + reG * inv / 255))
                            composite[rindex * 4 + 2] = UInt8(min(255, fb + reB * inv / 255))
                            composite[rindex * 4 + 3] = 0xff
                        }
                    }
                }
            }
        }

        // HUD layer (index 6) — rendered via GameUI component tree to GPU HUD texture.
        // Composited in fragment shader via source-over alpha on texture(2).
        if var gameUI = gameUI, let state = gameModel.displayState {
            let hudList = gameUI.displayList(state: state)
            let hudPixels = DisplayListRaster.overlay(hudList)
            hudPixels.withUnsafeBytes { bytes in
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

        // Light map from RenderFrame's lightSources
        let lightPixels = FixturePixels.lightMapFromRenderFrame(renderFrame: renderFrame, viewport: viewport, camera: camera)
        let lightEnd = ProcessInfo.processInfo.systemUptime
        lightPixels.withUnsafeBytes { bytes in
            lightTexture.replace(region: MTLRegionMake2D(0, 0, textureWidth, textureHeight),
                                 mipmapLevel: 0, withBytes: bytes.baseAddress!,
                                 bytesPerRow: textureWidth * 4)
        }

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
            pixels: [UInt8](repeating: 0, count: Int(viewport.width) * Int(viewport.height) * 4),
            renderedChunks: 0,
            drawCalls: 0
        )

        let textureWidth = Int(viewport.width)
        let textureHeight = Int(viewport.height)
        let pixelCount = textureWidth * textureHeight
        guard layerOutput.pixels.count >= pixelCount * 4 else { return }

        // Create material and light textures for this frame at drawable size
        let textureDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: textureWidth, height: textureHeight, mipmapped: false
        )
        textureDescriptor.usage = [.shaderRead]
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

    private func report(_ message: String) {
        NSLog("%@", message)
        DispatchQueue.main.async { [onError] in onError(message) }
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
        float2 uvs[] = { float2(0, 1), float2(1, 1), float2(0, 0) };
        return { float4(positions[id], 0, 1), uvs[id] };
    }
    fragment float4 fragmentMain(VertexOut in [[stage_in]],
                                  texture2d<float> image [[texture(0)]],
                                  texture2d<float> light [[texture(1)]],
                                  texture2d<float> hud [[texture(2)]],
                                  constant float &ambient [[buffer(0)]],
                                  sampler smp [[sampler(0)]]) {
        float4 base = image.sample(smp, in.uv);
        float4 lightColor = light.sample(smp, in.uv);
        float4 hudColor = hud.sample(smp, in.uv);
        // Composite: base * ambient + light, then source-over blend HUD alpha
        float3 baseLight = base.rgb * ambient + lightColor.rgb;
        float3 outColor = mix(baseLight, hudColor.rgb, hudColor.a);
        return float4(clamp(outColor, 0.0, 1.0), 1.0);
    }

    // Material tile atlas shaders
    struct MaterialVertexOut { float4 position [[position]]; float2 uv; };
    vertex MaterialVertexOut materialVertex(uint id [[vertex_id]]) {
        float2 positions[] = { float2(-1, -1), float2(3, -1), float2(-1, 3) };
        float2 uvs[] = { float2(0, 1), float2(1, 1), float2(0, 0) };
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
