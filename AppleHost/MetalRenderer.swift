import Foundation
import GamePresentation
import Metal
import MetalKit
import SimulationCore

/// Where one frame is drawn: a color texture and what to do with the command
/// buffer before it is committed. Every draw path acquires its target through
/// `MetalRenderer.frameTargetProvider`, so the draw code is the same whether
/// the frame goes to the view's drawable or to an offscreen texture.
struct FrameTarget {
    /// The `.bgra8Unorm` color attachment the frame is drawn into.
    let texture: MTLTexture
    /// Called with the frame's command buffer after its last encoder ends and
    /// before `commit()` (present the drawable, schedule a readback, ...).
    let finish: (MTLCommandBuffer) -> Void
}

final class MetalRenderer: NSObject, MTKViewDelegate {
    private let device: MTLDevice
    private var queue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private var materialPipeline: MTLRenderPipelineState?
    private var figurePipeline: MTLRenderPipelineState?
    private var lightingPipeline: MTLComputePipelineState?
    /// Set with `lightingPipeline`: a threadgroup that nests in one light tile.
    private var lightingThreadgroup: MTLSize?
    private var lightingPipelineFailure: String?
    private var didReportLightingFailure = false
    private var didLogFrameFailure = false
    private var didReportDroppedFigures = false
    private var samplerState: MTLSamplerState?
    private var lightSamplerState: MTLSamplerState?
    private var materialAtlasTexture: MTLTexture?
    private let onError: (String) -> Void
    private let onViewport: (FixtureViewport) -> Void
    private let onRasterizeTime: (UInt64) -> Void
    private let onLightMapTime: (UInt64) -> Void
    private let onFrameTime: (UInt64) -> Void
    private let onUpdate: (Double) -> Void
    private var lastDrawableSize: CGSize?
    /// Metal HUD component tree root (GameUI). Built for `hudCanvas`; rebuilt when it changes.
    private var gameUI: GameUI?
    /// Canvas the current `gameUI` was built for.
    private var hudCanvas: HUDCanvas?
    /// Where the last HUD display list was drawn, in drawable pixels, and its size.
    /// `hitTest` maps clicks through this so input matches what is on screen.
    private var lastHUDPlacement: (rect: CGRect, listWidth: Int, listHeight: Int)?
    /// State and canvas of the frame `drawHUDOnly` last presented. Menu screens are
    /// static, so an unchanged pair skips the frame entirely (the layer keeps showing
    /// it). Any other draw path clears this so returning to a menu redraws.
    private var presentedHUDOnly: (state: DisplayListState, canvas: HUDCanvas, drawableSize: CGSize)?
    /// Called on the main thread after each successful `gameUI.displayList(state:)`
    /// build, so platform hosts can refresh accessibility elements.
    var onDisplayStateDrawn: (() -> Void)?
    private var lastFrameStart: Double?
    var worldBounds: FixtureViewport.CellRange? = nil

    /// Supplies the target of each frame; nil skips the frame. The default is
    /// the view's current drawable, presented when the frame is committed.
    /// Called at most once per frame, after the frame is known to draw.
    var frameTargetProvider: @MainActor (MTKView) -> FrameTarget? = { MetalRenderer.drawableTarget(in: $0) }

    /// The window target: `view.currentDrawable`, presented on finish.
    @MainActor
    static func drawableTarget(in view: MTKView) -> FrameTarget? {
        guard let drawable = view.currentDrawable else { return nil }
        return FrameTarget(texture: drawable.texture, finish: { $0.present(drawable) })
    }

    /// Pending camera events from simulation ticks that have not yet been delivered to CameraController.
    /// Unbounded queue: simulation publishes every tick via GameModel's publication-boundary queue,
    /// renderer drains at display rate. Each event is drained exactly once in tick order.
    /// Retention is unbounded (limited only by memory); overflow policy is deliberate retention
    /// to guarantee exactly-once delivery. The renderer drains at display rate to bound memory
    /// in practice. If a renderer stalls, events accumulate and are delivered when drawing resumes.
    private struct PendingEvent: Equatable {
        let tick: UInt64
        let events: [CameraEvent]
        let targetCenter: SIMD2<Float>
    }
    private var pendingEvents: [PendingEvent] = []

    /// A single-sample pass that clears `target` to `clearColor` and stores it.
    private static func renderPass(for target: FrameTarget, clearColor: MTLClearColor) -> MTLRenderPassDescriptor {
        let descriptor = MTLRenderPassDescriptor()
        descriptor.colorAttachments[0].texture = target.texture
        descriptor.colorAttachments[0].loadAction = .clear
        descriptor.colorAttachments[0].storeAction = .store
        descriptor.colorAttachments[0].clearColor = clearColor
        return descriptor
    }

    // Resident chunk texture atlas
    private var atlas: ChunkAtlas?
    /// Atlas inputs of the bundle last applied to `atlas`; `nil` forces a reset.
    private var atlasSync: AtlasSyncState?

    /// Test seams: the resident atlas and the state it was last synced to.
    var atlasForTesting: ChunkAtlas? { atlas }
    var atlasSyncForTesting: AtlasSyncState? { atlasSync }

    /// Frames committed and not yet completed, across the lit and canvas paths.
    private static let maxFramesInFlight = 3
    /// Every drawn frame holds one permit until its command buffer completes.
    let frameGate = FrameInFlightGate(limit: MetalRenderer.maxFramesInFlight)
    /// The lit path's textures and buffers, one slot per frame in flight.
    let lightingRing: LightingFrameRing
    /// The witch's picture, redrawn each lit frame. The only copy, so its
    /// buffers are reused.
    private var witchLayer = WitchLayer()
    /// The creatures' pictures, redrawn each lit frame; reused as hers is.
    private var figureLayer = CreatureFigureLayer()
    /// Where the shader draws each slot of `figureLayer`, refilled each lit frame.
    private var figureInstances: [CreatureFigureInstance] = []
    /// The most windows any frame so far had. The atlas has room for them, so a
    /// falling count does not make the ring recreate its textures.
    private var highestFigureWindowCount = 0

    /// The frame steps a test can make fail.
    enum FrameStep: CaseIterable {
        case commandBuffer, computeEncoder, renderEncoder
    }
    /// Test seam: this step of every frame fails as if Metal returned nil.
    var failingStepForTesting: FrameStep?

    // Weak reference to GameModel for renderFrame access
    private weak var gameModel: GameModel?

    // Camera interpolation controller (renderer owns interpolation)
    private var cameraController: CameraController?
    /// The simulation's fixed tick interval, over which the camera moves to each new tick.
    private static let cameraTickInterval = FixedTickScheduler().interval
    /// Test seams: the clock `draw(in:)` reads (the publication times' clock) and
    /// the follow camera of the last run frame.
    var frameClock: () -> Double = { ProcessInfo.processInfo.systemUptime }
    private(set) var followCameraForTesting: RenderCamera?
    /// Test seam: the previous frame's tick and the alpha the last frame drew creatures and
    /// projectiles with; `(nil, 1)` draws them at the current tick's positions.
    private(set) var entityInterpolationForTesting: (previousTick: UInt64?, alpha: Float)?
    /// Last simulation frame tick that was delivered to CameraController.
    private var lastDeliveredFrameTick: UInt64 = 0
    /// Last observed run generation; resets delivery state when it changes.
    private var lastRunGeneration: UInt64? = nil

    // Stored graphics settings (read in draw, set via GraphicsSettingsSink)
    internal var _vsyncEnabled: Bool = true
    internal var _fpsCap: Int = 60

    // Material tile atlas (CPU-side source of truth, generated at startup)
    private let materialAtlas = MaterialAtlas()

    init(device: MTLDevice,
         onError: @escaping (String) -> Void,
         onViewport: @escaping (FixtureViewport) -> Void,
         onRasterizeTime: @escaping (UInt64) -> Void,
         onLightMapTime: @escaping (UInt64) -> Void,
         onFrameTime: @escaping (UInt64) -> Void,
         onUpdate: @escaping (Double) -> Void,
         worldBounds: FixtureViewport.CellRange? = nil) {
        self.device = device
        self.worldBounds = worldBounds
        self.onError = onError
        self.onViewport = onViewport
        self.onRasterizeTime = onRasterizeTime
        self.onLightMapTime = onLightMapTime
        self.onFrameTime = onFrameTime
        self.onUpdate = onUpdate
        self.lightingRing = LightingFrameRing(device: device, slotCount: Self.maxFramesInFlight)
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
            self.materialAtlasTexture = makeAtlasTexture(from: materialAtlas.pixels, width: materialAtlas.width, height: materialAtlas.height)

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

            // Creature figures pipeline (same library), drawn over the composite
            let figureDescriptor = MTLRenderPipelineDescriptor()
            figureDescriptor.vertexFunction = library.makeFunction(name: "figureVertex")
            figureDescriptor.fragmentFunction = library.makeFunction(name: "figureFragment")
            figureDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            self.figurePipeline = try device.makeRenderPipelineState(descriptor: figureDescriptor)

            // Lighting compute pipeline; the threadgroup nests in one light tile.
            do {
                let lightingLibrary = try device.makeLibrary(source: LightingShaderSource.metal, options: nil)
                guard let lightingFunction = lightingLibrary.makeFunction(name: LightingShaderSource.kernelFunctionName) else {
                    throw NSError(domain: "MetalRenderer", code: 1, userInfo: [NSLocalizedDescriptionKey: "Metal lightingCompute function is missing"])
                }
                let lightingPipeline = try device.makeComputePipelineState(function: lightingFunction)
                if let threadgroup = LightingShaderSource.threadgroupSize(
                    maxTotalThreadsPerThreadgroup: lightingPipeline.maxTotalThreadsPerThreadgroup
                ) {
                    self.lightingPipeline = lightingPipeline
                    self.lightingThreadgroup = MTLSize(width: threadgroup.width, height: threadgroup.height, depth: 1)
                } else {
                    let message = "Metal lighting pipeline allows fewer than \(LightTileLists.tileSize) threads per threadgroup; using CPU lighting fallback."
                    self.lightingPipelineFailure = message
                    reportLightingFailureOnce(message)
                }
            } catch {
                let message = "Could not create Metal lighting pipeline; using CPU lighting fallback: \(error.localizedDescription)"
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
        // SwiftUI calls this on every view update: only another model starts the camera
        // and delivery state over. Run changes reset in `draw(in:)`.
        if cameraController == nil || self.gameModel !== gameModel {
            // The run seed gives deterministic shake noise.
            cameraController = CameraController(seed: seed, tickInterval: Self.cameraTickInterval)
            pendingEvents.removeAll()
            lastRunGeneration = nil
            lastDeliveredFrameTick = 0
        }
        self.gameModel = gameModel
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
            // Hit-test against the registry and placement of the HUD that is on
            // screen now (populated by the last draw), so clicks land on what
            // the player sees.
            guard let gameUI = gameUI, let point = hudListPoint(x: x, y: y, view: view),
                  point.isInsideHUD else { return nil }
            return gameUI.hitTest(x: point.x, y: point.y)
        }
    }

    /// The pressed slider with its progress at view x, also beyond the HUD's
    /// edges; nil if `pressed` is not a slider. Drives a captured slider drag.
    public func sliderDrag(_ pressed: DisplayActionTag, toX x: Int, view: MTKView) -> DisplayActionTag? {
        MainActor.assumeIsolated {
            guard let point = hudListPoint(x: x, y: 0, view: view) else { return nil }
            return pressed.sliderTag(atListX: point.x)
        }
    }

    /// View points → drawable pixels → display-list pixels of the HUD on screen.
    @MainActor
    private func hudListPoint(x: Int, y: Int, view: MTKView) -> (x: Int, y: Int, isInsideHUD: Bool)? {
        guard let placement = lastHUDPlacement,
              view.bounds.width > 0, view.bounds.height > 0,
              placement.rect.width > 0, placement.rect.height > 0 else { return nil }
        let drawableX = Double(x) * Double(view.drawableSize.width) / Double(view.bounds.width)
        let drawableY = Double(y) * Double(view.drawableSize.height) / Double(view.bounds.height)
        let localX = drawableX - Double(placement.rect.minX)
        let localY = drawableY - Double(placement.rect.minY)
        let isInsideHUD = localX >= 0 && localY >= 0
            && localX < Double(placement.rect.width) && localY < Double(placement.rect.height)
        return (x: Int(localX * Double(placement.listWidth) / Double(placement.rect.width)),
                y: Int(localY * Double(placement.listHeight) / Double(placement.rect.height)),
                isInsideHUD: isInsideHUD)
    }

    /// Hit regions registered during the last HUD display-list build, mapped
    /// into `view`'s points (the space `hitTest` receives), for platform
    /// accessibility overlays. This is the inverse of `hitTest`'s mapping:
    /// display-list pixels → placement in drawable pixels → view points.
    @MainActor
    func lastHitRegions(in view: MTKView) -> [HitRegion] {
        guard let gameUI = gameUI, let placement = lastHUDPlacement,
              placement.listWidth > 0, placement.listHeight > 0,
              view.drawableSize.width > 0, view.drawableSize.height > 0 else { return [] }
        let toPointsX = Double(view.bounds.width) / Double(view.drawableSize.width)
        let toPointsY = Double(view.bounds.height) / Double(view.drawableSize.height)
        let pixelX = Double(placement.rect.width) / Double(placement.listWidth)
        let pixelY = Double(placement.rect.height) / Double(placement.listHeight)
        return gameUI.hitRegistry.allRegions.map { region in
            let minX = (Double(placement.rect.minX) + Double(region.rect.x) * pixelX) * toPointsX
            let minY = (Double(placement.rect.minY) + Double(region.rect.y) * pixelY) * toPointsY
            let maxX = (Double(placement.rect.minX) + Double(region.rect.x + region.rect.width) * pixelX) * toPointsX
            let maxY = (Double(placement.rect.minY) + Double(region.rect.y + region.rect.height) * pixelY) * toPointsY
            let x = Int(minX.rounded(.down)), y = Int(minY.rounded(.down))
            return HitRegion(rect: DisplayRect(x: x, y: y,
                                               width: Int(maxX.rounded(.up)) - x,
                                               height: Int(maxY.rounded(.up)) - y),
                             tag: region.tag)
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    @MainActor
    func draw(in view: MTKView) {
        // Apply stored graphics flags (main-thread only; MTKView delegate).
        // vsync on → cap at fpsCap; vsync off → uncap at 120 Hz ceiling.
        view.preferredFramesPerSecond = _vsyncEnabled ? _fpsCap : 120

        // NSLog("[MetalRenderer.draw] called, drawableSize=%fx%f", view.drawableSize.width, view.drawableSize.height)
        let frameStart = frameClock()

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

        // The bundle and its publication time come from one front-buffer read, so the
        // camera stamps each new tick with when it was published (same clock as frameStart).
        guard let gameModel = gameModel,
              let publication = gameModel.currentPublication else {
            if let interval = frameIntervalUs { onFrameTime(interval) }
            return
        }
        let bundle = publication.bundle

        // Run isolation: reset delivery state when run generation changes.
        // This captures same-seed restarts and any generation change.
        if lastRunGeneration != nil && bundle.runGeneration != lastRunGeneration! {
            pendingEvents.removeAll()
            cameraController = CameraController(seed: bundle.seed, tickInterval: Self.cameraTickInterval)
            lastDeliveredFrameTick = 0
        }
        lastRunGeneration = bundle.runGeneration

        // Drain camera events from GameModel's publication-boundary queue.
        // These events were captured at the exact moment the simulation worker
        // published each bundle, so they include events from ticks whose frames
        // were never rendered (overwritten before the next draw).
        // Pass current runGeneration so stale events from a previous run are discarded.
        let publishedEvents = gameModel.drainPendingCameraEvents(for: bundle.runGeneration)
        for published in publishedEvents {
            let pending = PendingEvent(
                tick: published.tick,
                events: published.events,
                targetCenter: published.targetCenter
            )
            pendingEvents.append(pending)
        }

        // Loading screen path: a run start is in progress (GameModel clears
        // loadingProgress on that run's first valid frame). Checked regardless of
        // bundle.renderFrame, which may still be the previous run's frame.
        // Renders through the GPU pipeline (DisplayList → Metal) instead of SwiftUI.
        if gameModel.appScreen.advancesSimulation, let loadingProgress = gameModel.loadingProgress {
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

        // A screen draws a world only when it belongs to a run: after Quit to
        // Menu the front bundle still holds the abandoned run's frame, which
        // must not show through the translucent menu fills.
        if !gameModel.showsRunWorld {
            drawHUDOnly(
                in: view,
                frameStart: frameStart,
                frameIntervalUs: frameIntervalUs,
                deltaTime: deltaTime
            )
            return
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

        // Camera: a run follows the player through CameraController's interpolation;
        // scenario playback keeps the scenario's fixed framing (no follow, shake or zoom).
        // Creatures and projectiles use the frame pair and alpha the camera moved with.
        let renderCamera: RenderCamera?
        let renderViewportCenter: CellPosition
        let entityInterpolation: (previous: RenderFrame?, alpha: Float)
        if let sandbox = bundle.sandbox {
            renderCamera = nil
            renderViewportCenter = sandbox.cameraCenter
            entityInterpolation = (nil, 1)
        } else {
            guard var cameraController = cameraController else { return }

            // Drain pending events up to and including the current render frame's tick.
            // Events are delivered in tick order, each exactly once. They add trauma only:
            // the interpolation pair holds real frames.
            while let nextPending = pendingEvents.first, nextPending.tick <= renderFrame.tick {
                cameraController.applyEvents(nextPending.events, targetCenter: nextPending.targetCenter,
                                             tick: nextPending.tick)
                pendingEvents.removeFirst()
            }

            // Advance with the actual current render frame (may have empty events).
            // This applies trauma decay for the actual display deltaTime.
            let followCamera = cameraController.advance(
                newFrame: renderFrame,
                displayTime: frameStart,
                deltaTime: deltaTime,
                arrivalTime: publication.publishedAt
            )
            self.cameraController = cameraController
            followCameraForTesting = followCamera
            entityInterpolation = cameraController.entityInterpolation(for: renderFrame)
            lastDeliveredFrameTick = renderFrame.tick
            renderCamera = followCamera
            renderViewportCenter = CellPosition(
                x: Int(followCamera.position.x.rounded()),
                y: Int(followCamera.position.y.rounded())
            )
        }
        entityInterpolationForTesting = (entityInterpolation.previous?.tick, entityInterpolation.alpha)

        // Use the camera for both rendering and input, clamping it to the world
        // bounds so edge cells stay aligned with the visible chunks; a run's
        // clamp leaves room for the safe area so the world's edge row clears it.
        let currentWorldBounds = bundle.worldBounds ?? worldBounds
        guard let viewport = Self.worldViewport(
            drawableSize: view.drawableSize,
            followCenter: renderViewportCenter,
            sandbox: bundle.sandbox,
            worldBounds: currentWorldBounds,
            safeAreaInsets: Self.drawableSafeAreaInsets(of: view)
        ) else {
            if let interval = frameIntervalUs { onFrameTime(interval) }
            return
        }
        let cameraPosition: SIMD2<Float>
        let cameraZoom: Float
        if let renderCamera {
            cameraPosition = SIMD2<Float>(
                renderCamera.position.x + Float(viewport.center.x - renderViewportCenter.x),
                renderCamera.position.y + Float(viewport.center.y - renderViewportCenter.y)
            )
            cameraZoom = renderCamera.zoom
        } else {
            cameraPosition = SIMD2<Float>(Float(viewport.center.x), Float(viewport.center.y))
            cameraZoom = 1.0
        }
        if let inputView = view as? InputMetalViewProtocol {
            inputView.renderViewport = viewport
        }
        // NSLog("[MetalRenderer] viewport: x=%.1f y=%.1f w=%.1f h=%.1f cols=%d rows=%d center=(%d,%d) drawable=(%.0f,%.0f)", viewport.x, viewport.y, viewport.width, viewport.height, viewport.columns, viewport.rows, viewport.center.x, viewport.center.y, view.drawableSize.width, view.drawableSize.height)
        // NSLog("[MetalRenderer] cameraState pos=(%.2f,%.2f) target=(%.2f,%.2f)", cameraState.currentPosition.x, cameraState.currentPosition.y, cameraState.targetPosition.x, cameraState.targetPosition.y)
        // for ls in renderFrame.lightSources {
        //     NSLog("[MetalRenderer] light: id=%llu type=%@ pos=(%d,%d) color=(%.2f,%.2f,%.2f) int=%.2f r=%.1f", ls.id, ls.type.rawValue, ls.position.x, ls.position.y, ls.color.x, ls.color.y, ls.color.z, ls.intensity, ls.radius)
        // }

        // Scenario framing never reaches the model or worker viewport. Only a run's
        // frame records the size, so the first run frame after playback republishes
        // whenever the drawable changed meanwhile.
        if bundle.sandbox == nil, lastDrawableSize != view.drawableSize {
            lastDrawableSize = view.drawableSize
            DispatchQueue.main.async { [onViewport] in onViewport(viewport) }
        }

        // HUD canvas covers the world viewport rect; publish it before reading displayState.
        guard let worldHUDCanvas = HUDCanvas(destinationWidth: Int(viewport.width),
                                             destinationHeight: Int(viewport.height)) else {
            if let interval = frameIntervalUs { onFrameTime(interval) }
            return
        }
        prepareHUD(for: worldHUDCanvas, in: view,
                   destination: CGRect(x: viewport.x, y: viewport.y,
                                       width: viewport.width, height: viewport.height))
        presentedHUDOnly = nil
        // Mapped with this frame's viewport, so the cell under a still pointer
        // follows the camera.
        if let inputView = view as? InputMetalViewProtocol {
            gameModel.updateBrushPointer(inputView.pointerLocation.flatMap {
                BrushOutline.sample(viewX: Double($0.x), viewY: Double($0.y),
                                    viewWidth: Double(view.bounds.width), viewHeight: Double(view.bounds.height),
                                    drawableWidth: Double(view.drawableSize.width),
                                    drawableHeight: Double(view.drawableSize.height),
                                    viewport: viewport, worldBounds: inputView.worldBounds,
                                    canvasWidth: worldHUDCanvas.width, canvasHeight: worldHUDCanvas.height)
            })
        }

        guard let queue, let pipeline, let figurePipeline else { return }
        let permit = frameGate.acquire()
        defer { permit.releaseIfUnused() }
        guard let target = frameTargetProvider(view) else { return }
        let descriptor = Self.renderPass(for: target, clearColor: view.clearColor)
        lightingRing.beginFrame()

        let textureWidth = viewport.columns
        let textureHeight = viewport.rows
        guard let materialTexture = lightingRing.texture(.materialTexture, width: textureWidth, height: textureHeight,
                                                         pixelFormat: .rgba8Unorm, usage: [.shaderRead, .shaderWrite]),
              let witchTexture = lightingRing.texture(.witchTexture, width: WitchRasterizer.width,
                                                      height: WitchRasterizer.height,
                                                      pixelFormat: .rgba8Unorm, usage: [.shaderRead]),
              let hatTexture = lightingRing.texture(.hatTexture, width: WitchRasterizer.width,
                                                    height: WitchRasterizer.height,
                                                    pixelFormat: .rgba8Unorm, usage: [.shaderRead]),
              let lightTexture = lightingRing.texture(.lightTexture, width: textureWidth, height: textureHeight,
                                                      pixelFormat: .rgba8Unorm, usage: [.shaderRead, .shaderWrite]),
              let hudTexture = lightingRing.texture(.hudTexture, width: worldHUDCanvas.width,
                                                    height: worldHUDCanvas.height,
                                                    pixelFormat: .rgba8Unorm, usage: [.shaderRead]),
              failingStepForTesting != .commandBuffer,
              let buffer = queue.makeCommandBuffer() else {
            report("Could not create Metal frame resources.")
            return
        }

        let camera = RenderCamera(
            position: cameraPosition,
            zoom: cameraZoom,
            columns: viewport.columns,
            rows: viewport.rows,
            longEdgeCells: max(viewport.columns, viewport.rows)
        )

        let rasterStart = ProcessInfo.processInfo.systemUptime

        // --- Atlas update / resync ---
        let visibleRegion = viewport.visibleChunks
        // Streamed run residency mask; nil for a Cave Run.
        let residentChunks = bundle.residentChunks
        let nextAtlasSync = AtlasSyncState(
            runGeneration: bundle.runGeneration,
            seed: bundle.seed,
            level: bundle.level,
            columns: viewport.columns,
            rows: viewport.rows,
            tick: bundle.tick,
            isSandbox: bundle.sandbox != nil
        )

        switch Self.atlasAction(last: atlasSync, next: nextAtlasSync,
                                hasAtlas: atlas != nil, hasIncremental: bundle.incrementalSnapshot != nil) {
        case .reset:
            // Full resync: new atlas, rasterize all visible chunks from full snapshot
            atlas = ChunkAtlas(device: device)
            uploadVisibleChunks(of: bundle.snapshot, in: visibleRegion, frame: renderFrame.tick,
                                background: renderFrame.background)
        case .refreshVisible:
            // Same atlas, every visible chunk re-rasterized: dirty chunks of skipped
            // bundles are not lost. The sandbox chunk set is fixed per generation,
            // so retainOnly keeps every chunk in visibleRegion.
            let uploaded = uploadVisibleChunks(of: bundle.snapshot, in: visibleRegion, frame: renderFrame.tick,
                                               background: renderFrame.background)
            atlas?.retainOnly(allKeys: uploaded, visibleRegion: visibleRegion)
        case .incremental:
            guard let incremental = bundle.incrementalSnapshot else { break }
            // Incremental update: evict removed and upload dirty via ChunkAtlas.update
            atlas?.update(incremental, frame: renderFrame.tick) { chunk, _ in
                FixturePixels.rasterizeChunk(chunk: chunk, frame: renderFrame.tick,
                                             background: renderFrame.background)
            }
            // Re-upload shimmer chunks (water, lava, fire, slime, blood, acid, burning pitch/oil)
            // from the snapshot to keep animation playing. Matches FixturePixels per-frame shimmer.
            // A streamed run holds up to 324 chunks, so only visible ones are re-uploaded.
            let snapshot = bundle.snapshot
            for chunk in snapshot.fullChunks
            where incremental.allKeys.contains(chunk.position)
                && (residentChunks == nil || visibleRegion.contains(chunk.position)) {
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
                    let pixels = FixturePixels.rasterizeChunk(chunk: chunk, frame: renderFrame.tick,
                                                              background: renderFrame.background)
                    atlas?.uploadChunk(pixels: pixels, to: chunk.position)
                }
            }
            // Retain only allKeys ∪ visibleRegion to bound atlas memory; with a
            // residency mask, only held resident chunks (no visible safety net).
            atlas?.retainOnly(allKeys: incremental.allKeys, visibleRegion: visibleRegion,
                              residentChunks: residentChunks)
        case .keep:
            break
        }
        atlasSync = nextAtlasSync

        // --- Build material base (background + materials) from atlas CPU pixel buffers ---
        // Matches FixturePixels.rasterize math exactly: uses viewport.center (integer) for parity.
        let pixelCount = textureWidth * textureHeight
        let chunkSize = Simulation.chunkWidth
        // Use camera position for projection to match FixturePixels.rasterizeFromRenderFrame
        // and avoid edge misalignment when viewport is clamped.
        let camX = Int(camera.position.x.rounded())
        let camY = Int(camera.position.y.rounded())
        let halfWidth = viewport.columns / 2
        // Seed with the frame's biome background, world-locked with the chunk
        // projection below (row 0 shows world row camY + rows / 2 - 1), as
        // FixturePixels.rasterizeFromRenderFrame does; `.none` is the legacy
        // UInt32(0xff1f140f) little-endian = [0x0f, 0x14, 0x1f, 0xff].
        // Viewport pixels not covered by a resident chunk stay background, not black.
        // Layer 1 is opaque and overwrites every atlas/base-seed pixel in the
        // viewport, so a stale atlas background never shows: cave biome changes
        // coincide with a level change or a sanctuary tick restart (both reset
        // the atlas), and streamed chunk pixels are a pure function of cell and
        // generator, so the background needs no reset key.
        // Alpha is the lit flag read by `fragmentMain`, never coverage: 255 = lit
        // (every scene writer below), 0 = unlit (`ExitBandMarker.unlitAlpha`, the
        // exit marker's dashes). No other value may reach the texture.
        var composite = [UInt8](repeating: 0, count: pixelCount * 4)
        BackgroundPattern.fill(&composite, width: textureWidth, height: textureHeight,
                               originX: camX - halfWidth, topY: camY + viewport.rows / 2 - 1,
                               source: renderFrame.background)
        // row 0 = top of viewport; world Y increases upward.
        // Chunk top cell is at worldY = chunk.y * chunkSize + (chunkSize - 1).
        // Viewport y for that cell: viewport.rows / 2 - 1 - worldY + centerY
        // So chunk top-left viewport y = viewport.rows / 2 - 1 - (chunkWorldY + chunkSize - 1) + centerY
        //                          = viewport.rows / 2 - chunkWorldY - chunkSize + centerY
        var drawnChunks = 0
        for chunkPos in visibleRegion.positions {
            guard let chunkPixels = atlas?.pixelBuffer(for: chunkPos) else { continue }
            drawnChunks += 1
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
        gameModel.recordRenderedChunks(drawnChunks)

        // --- Overlays: execute RenderGraph for all passes ---
        let graph = RenderGraph.defaultGraph
        let layers = graph.execute(
            frame: renderFrame,
            viewport: viewport,
            camera: camera,
            snapshot: bundle.snapshot,
            includeLighting: false,
            previousFrame: entityInterpolation.previous,
            interpolationAlpha: entityInterpolation.alpha
        )
        let lightStart = ProcessInfo.processInfo.systemUptime

        // Composite layer 1 (materials + hazard marks) over atlas base.
        // The atlas base and layer 1 materials are computed identically from the same snapshot,
        // so this correctly overlays the hazard marks without visual artifacts.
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

        // Streamed run: visible chunks inside the world that it does not hold as
        // resident draw as an unloaded fill; the safe-area band past a world
        // edge keeps the background. Layer 1 is opaque over the viewport, so the
        // fill goes after it and before the overlay layers.
        if let residentChunks {
            let unloaded = UnloadedChunkFill.unloadedChunks(viewport: viewport, worldBounds: currentWorldBounds,
                                                            residentChunks: residentChunks)
            if !unloaded.isEmpty {
                UnloadedChunkFill.apply(
                    to: &composite,
                    columns: viewport.columns,
                    rows: viewport.rows,
                    cameraX: camX,
                    cameraY: camY,
                    chunks: unloaded
                )
            }
        }

        // The witch is finer than a cell, so she has her own picture, drawn by the
        // fragment shader over the cells; a hat off her head has a second one. Each
        // step below that writes a cell in front of them is resolved into them too.
        witchLayer.draw(
            renderFrame.drawnWitch(previous: entityInterpolation.previous, alpha: entityInterpolation.alpha),
            cameraX: camX,
            cameraY: camY,
            columns: viewport.columns,
            rows: viewport.rows
        )
        witchLayer.hideHazardMarks(in: bundle.snapshot, player: renderFrame.playerPosition)

        // The creatures too, in front of her and of everything but the boss and pickups.
        figureLayer.draw(
            renderFrame.drawnCreatures(previous: entityInterpolation.previous, alpha: entityInterpolation.alpha),
            cameraX: camX,
            cameraY: camY,
            columns: viewport.columns,
            rows: viewport.rows
        )

        // Projectiles, particles, boss and pickups (layers 2..4), shared with RenderGraph.composite.
        RenderGraph.compositeDynamicLayers(layers, onto: &composite, pixelCount: pixelCount)
        witchLayer.applyDynamicLayers(layers)
        figureLayer.hideOpaqueCells(of: layers[4])
        // Blast flash overlay (matches RenderGraph.composite: uses camera.position for projection).
        let flash = FixturePixels.applyBlastFlash(
            renderFrame.blastFlash,
            frameTick: renderFrame.tick,
            to: &composite,
            columns: viewport.columns,
            rows: viewport.rows,
            cameraX: camX,
            cameraY: camY
        )
        witchLayer.applyFlash(flash)
        figureLayer.applyFlash(flash)

        // Exit band marker, written unlit: the shader skips lighting for its
        // dashes, so they keep a fixed colour in the dark (matches RenderGraph.composite).
        ExitBandMarker.draw(
            into: &composite,
            columns: viewport.columns,
            rows: viewport.rows,
            boundaryRow: renderFrame.exitBoundaryRow,
            tick: renderFrame.tick,
            cameraX: camX,
            cameraY: camY,
            alpha: ExitBandMarker.unlitAlpha
        )
        witchLayer.hideExitDashes(boundaryRow: renderFrame.exitBoundaryRow, tick: renderFrame.tick)
        figureLayer.hideExitDashes(boundaryRow: renderFrame.exitBoundaryRow, tick: renderFrame.tick)

        // HUD layer (index 6) — rendered via GameUI component tree to GPU HUD texture.
        // Composited in fragment shader via source-over alpha on texture(2).
        // The HUD texture is canvas-sized; the shader samples it by UV over the
        // same viewport rect as the world, so it stays independent of the cell grid.
        if var gameUI = gameUI, let state = gameModel.displayState {
            let hudList = gameUI.displayList(state: state)
            // Persist the mutated copy so hitRegistry is visible to hitTest/lastHitRegions.
            self.gameUI = gameUI
            lastHUDPlacement = (rect: CGRect(x: viewport.x, y: viewport.y,
                                             width: viewport.width, height: viewport.height),
                                listWidth: hudList.width, listHeight: hudList.height)
            onDisplayStateDrawn?()
            uploadHUD(DisplayListRaster.overlay(hudList), width: hudList.width, height: hudList.height,
                      to: hudTexture, canvas: worldHUDCanvas)
        } else {
            // No HUD state: clear HUD texture to fully transparent.
            lastHUDPlacement = nil
            Self.clearHUD(hudTexture, canvas: worldHUDCanvas)
        }

        // Upload composited material + overlays to materialTexture
        composite.withUnsafeBytes { bytes in
            materialTexture.replace(region: MTLRegionMake2D(0, 0, textureWidth, textureHeight),
                                    mipmapLevel: 0, withBytes: bytes.baseAddress!,
                                    bytesPerRow: textureWidth * 4)
        }
        Self.upload(witchLayer.pixels, to: witchTexture)
        if witchLayer.isHatDrawn { Self.upload(witchLayer.hatPixels, to: hatTexture) }
        guard let figures = uploadFigures() else {
            report("Could not create Metal frame resources.")
            return
        }

        // Build only the presentation attenuation and glint masks and the light
        // tile lists on the CPU; light accumulation runs on Metal and writes the
        // texture sampled by the composite shader.
        let lightingCamera = LightingPass.projectionCamera(for: camera, viewport: viewport)
        let masks = LightingPass.lightMasks(
            snapshot: bundle.snapshot,
            viewport: viewport,
            camera: lightingCamera,
            residentChunks: bundle.residentChunks
        )
        // The wand light shines from the wand tip drawn above, not from the tick's.
        let drawnLights = renderFrame.drawnLightSources(
            previous: entityInterpolation.previous, alpha: entityInterpolation.alpha
        )
        var gpuLightingEncoded = false
        if let lightingPipeline, let lightingThreadgroup {
            if let attenuationTexture = lightingRing.texture(
                .attenuationTexture,
                width: textureWidth,
                height: textureHeight,
                pixelFormat: LightAttenuationMask.pixelFormat,
                usage: [.shaderRead]
            ), LightAttenuationMask.fill(attenuationTexture, texels: masks.attenuation,
                                         width: textureWidth, height: textureHeight),
               let glintTexture = lightingRing.texture(
                .glintTexture,
                width: textureWidth,
                height: textureHeight,
                pixelFormat: LightAttenuationMask.pixelFormat,
                usage: [.shaderRead]
               ), LightAttenuationMask.fill(glintTexture, texels: masks.glint,
                                            width: textureWidth, height: textureHeight) {
                let packedLights = LightingPass.packedLights(
                    from: drawnLights,
                    camera: lightingCamera,
                    width: textureWidth,
                    height: textureHeight
                )
                let tileLists = LightTileLists(lights: packedLights, width: textureWidth, height: textureHeight)
                // Metal buffers cannot be empty: an unused placeholder element
                // stands in for no lights or no list entries.
                let lightBuffer = lightingRing.buffer(
                    .lightBuffer,
                    holding: packedLights.isEmpty ? [GPULight.zero] : packedLights
                )
                let tileOffsetsBuffer = lightingRing.buffer(.tileOffsetsBuffer, holding: tileLists.offsets)
                let tileIndicesBuffer = lightingRing.buffer(
                    .tileIndicesBuffer,
                    holding: tileLists.lightIndices.isEmpty ? [UInt32(0)] : tileLists.lightIndices
                )
                if let lightBuffer, let tileOffsetsBuffer, let tileIndicesBuffer {
                    if let encoder = failingStepForTesting == .computeEncoder
                        ? nil : buffer.makeComputeCommandEncoder() {
                        encoder.setComputePipelineState(lightingPipeline)
                        encoder.setTexture(lightTexture, index: LightingShaderSource.outputTextureIndex)
                        encoder.setTexture(attenuationTexture, index: LightingShaderSource.attenuationTextureIndex)
                        encoder.setTexture(glintTexture, index: LightingShaderSource.glintTextureIndex)
                        encoder.setBuffer(lightBuffer, offset: 0, index: LightingShaderSource.lightBufferIndex)
                        encoder.setBuffer(
                            tileOffsetsBuffer,
                            offset: 0,
                            index: LightingShaderSource.tileLightOffsetsBufferIndex
                        )
                        encoder.setBuffer(
                            tileIndicesBuffer,
                            offset: 0,
                            index: LightingShaderSource.tileLightIndicesBufferIndex
                        )
                        encoder.dispatchThreads(
                            MTLSize(width: textureWidth, height: textureHeight, depth: 1),
                            threadsPerThreadgroup: lightingThreadgroup
                        )
                        encoder.endEncoding()
                        gpuLightingEncoded = true
                    } else {
                        reportLightingFailureOnce("Could not create Metal lighting encoder; using CPU lighting fallback.")
                    }
                } else {
                    reportLightingFailureOnce("Could not create Metal light or tile-list buffers; using CPU lighting fallback.")
                }
            } else {
                reportLightingFailureOnce("Could not create Metal lighting mask textures; using CPU lighting fallback.")
            }
        } else {
            reportLightingFailureOnce(
                lightingPipelineFailure ?? "Metal lighting pipeline is unavailable; using CPU lighting fallback."
            )
        }
        if !gpuLightingEncoded {
            let lightPixels = LightingPass.lightMap(
                lightSources: drawnLights,
                snapshot: bundle.snapshot,
                viewport: viewport,
                camera: lightingCamera,
                residentChunks: bundle.residentChunks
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
        guard let encoder = failingStepForTesting == .renderEncoder
            ? nil : buffer.makeRenderCommandEncoder(descriptor: descriptor) else {
            report("Could not create render encoder.")
            return
        }
        encoder.setViewport(MTLViewport(originX: viewport.x, originY: viewport.y,
                                        width: viewport.width, height: viewport.height, znear: 0, zfar: 1))
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(materialTexture, index: 0)
        encoder.setFragmentTexture(lightTexture, index: 1)
        encoder.setFragmentTexture(hudTexture, index: 2)
        encoder.setFragmentTexture(witchTexture, index: 3)
        encoder.setFragmentTexture(hatTexture, index: 4)
        if let samplerState {
            encoder.setFragmentSamplerState(samplerState, index: 0)
        }
        if let lightSamplerState {
            encoder.setFragmentSamplerState(lightSamplerState, index: 1)
        }
        var ambient = renderFrame.ambientLevel
        encoder.setFragmentBytes(&ambient, length: MemoryLayout<Float>.size, index: 0)
        var witch = SIMD4<Float>(Float(witchLayer.column), Float(witchLayer.row),
                                 Float(viewport.columns), Float(viewport.rows))
        encoder.setFragmentBytes(&witch, length: MemoryLayout<SIMD4<Float>>.size, index: 1)
        // While she wears it the texture keeps an old picture, placed beyond the
        // grid, where no pixel reads it.
        var hat = SIMD4<Float>(Float(witchLayer.isHatDrawn ? witchLayer.hatColumn : viewport.columns + 1),
                               Float(witchLayer.isHatDrawn ? witchLayer.hatRow : viewport.rows + 1),
                               Float(viewport.columns), Float(viewport.rows))
        encoder.setFragmentBytes(&hat, length: MemoryLayout<SIMD4<Float>>.size, index: 2)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        if !figureLayer.windows.isEmpty {
            // Over the composite; light, HUD, samplers and ambient stay bound.
            encoder.setRenderPipelineState(figurePipeline)
            encoder.setFragmentTexture(figures.atlas, index: 0)
            var grid = SIMD2<Float>(Float(viewport.columns), Float(viewport.rows))
            encoder.setVertexBuffer(figures.instances, offset: 0, index: 0)
            encoder.setVertexBytes(&grid, length: MemoryLayout<SIMD2<Float>>.size, index: 1)
            encoder.setFragmentBytes(&grid, length: MemoryLayout<SIMD2<Float>>.size, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6,
                                   instanceCount: figureLayer.windows.count)
        }
        encoder.endEncoding()
        target.finish(buffer)
        observeFrameFailure(of: buffer)
        permit.commit(buffer)
        lightingRing.didCommit(buffer)
    }

    /// Renders the loading screen through the Metal pipeline at HUD canvas
    /// resolution: the `LoadingScreen` display list rastered over opaque black
    /// (`LoadingScreen.pixels`) becomes the base texture and is drawn with
    /// ambient=1.0 (no light, no HUD). No atlas or light map needed.
    @MainActor
    private func drawLoadingScreen(
        in view: MTKView,
        loadingProgress: LoadingScreenInput,
        frameStart: Double,
        frameIntervalUs: UInt64?
    ) {
        let permit = frameGate.acquire()
        defer { permit.releaseIfUnused() }
        guard let target = frameTargetProvider(view),
              let canvas = HUDCanvas(destinationWidth: target.texture.width,
                                     destinationHeight: target.texture.height) else { return }
        // No HUD is on screen while loading: clicks must not reach stale hit regions.
        lastHUDPlacement = nil
        presentedHUDOnly = nil
        let pixels = LoadingScreen.pixels(width: canvas.width, height: canvas.height, input: loadingProgress)
        guard let baseTexture = makeCanvasTexture(pixels, width: canvas.width, height: canvas.height,
                                                  canvas: canvas) else { return }
        if let interval = frameIntervalUs { onFrameTime(interval) }
        _ = drawCanvasQuad(into: target, base: baseTexture, hud: blankTexture(), placement: canvas.placement,
                           permit: permit)
    }

    /// HUD-only draw path for screens without a run world (`GameModel.showsRunWorld` false) or
    /// without a world render frame. Rasterizes the GameUI display list over opaque black at HUD
    /// canvas resolution (see `HUDCanvas`), so translucent fills dim black rather than a stale
    /// world, and draws it pixel-exact into the canvas placement with ambient=1.0.
    @MainActor
    private func drawHUDOnly(
        in view: MTKView,
        frameStart: Double,
        frameIntervalUs: UInt64?,
        deltaTime: Double
    ) {
        guard let gameModel = gameModel,
              let canvas = HUDCanvas(destinationWidth: Int(view.drawableSize.width),
                                     destinationHeight: Int(view.drawableSize.height)) else { return }
        // Publish the canvas before reading displayState so layouts use its size.
        prepareHUD(for: canvas, in: view,
                   destination: CGRect(x: canvas.placement.x, y: canvas.placement.y,
                                       width: canvas.placement.width, height: canvas.placement.height))
        guard var gameUI = gameUI, let state = gameModel.displayState else { return }
        // Nothing changed since the last presented menu frame: skip rasterizing,
        // uploading, and presenting (checked before acquiring a frame target).
        // The drawable size is part of the key: two sizes can share a canvas and
        // placement, and the old frame would otherwise be shown resampled.
        if let presented = presentedHUDOnly, presented.state == state, presented.canvas == canvas,
           presented.drawableSize == view.drawableSize {
            return
        }
        let permit = frameGate.acquire()
        defer { permit.releaseIfUnused() }
        guard let target = frameTargetProvider(view) else { return }

        let rasterStart = CFAbsoluteTimeGetCurrent()
        let displayList = gameUI.displayList(state: state)
        self.gameUI = gameUI
        lastHUDPlacement = (rect: CGRect(x: canvas.placement.x, y: canvas.placement.y,
                                         width: canvas.placement.width, height: canvas.placement.height),
                            listWidth: displayList.width, listHeight: displayList.height)
        onDisplayStateDrawn?()
        let hudRaster = DisplayListRaster.rasterize(displayList)
        onRasterizeTime(UInt64((CFAbsoluteTimeGetCurrent() - rasterStart) * 1_000_000))

        guard let hudTexture = makeCanvasTexture(hudRaster, width: displayList.width,
                                                 height: displayList.height, canvas: canvas) else { return }
        if let interval = frameIntervalUs { onFrameTime(interval) }
        if drawCanvasQuad(into: target, base: blankTexture(), hud: hudTexture, placement: canvas.placement,
                          permit: permit) {
            presentedHUDOnly = (state: state, canvas: canvas, drawableSize: view.drawableSize)
        }
    }

    /// Publishes `canvas` and its safe-area insets to GameModel and (re)builds the
    /// GameUI tree for it. `destination` is where the canvas is drawn, in drawable
    /// pixels. GameUI runs at scale 1: the canvas itself carries the pixel magnification.
    @MainActor
    private func prepareHUD(for canvas: HUDCanvas, in view: MTKView, destination: CGRect) {
        gameModel?.updateHUDCanvas(width: canvas.width, height: canvas.height,
                                   safeAreaInsets: hudSafeAreaInsets(in: view, destination: destination,
                                                                     canvas: canvas),
                                   minimumTouchTarget: hudMinimumTouchTarget(in: view, canvas: canvas))
        guard gameUI == nil || hudCanvas != canvas else { return }
        gameUI = GameUI.standard(canvas: canvas)
        hudCanvas = canvas
    }

    /// 44 points (Apple's minimum touch target) in canvas pixels of `canvas`:
    /// one canvas pixel is `pixelScale` drawable pixels.
    @MainActor
    private func hudMinimumTouchTarget(in view: MTKView, canvas: HUDCanvas) -> Int {
        guard view.drawableSize.width > 0, view.bounds.width > 0 else { return 44 }
        let pointsPerCanvasPixel = Double(canvas.pixelScale) * Double(view.bounds.width)
            / Double(view.drawableSize.width)
        return max(1, Int((44 / pointsPerCanvasPixel).rounded(.up)))
    }

    /// The view's safe area (macOS: title bar over full-size content; iOS: notch,
    /// status bar, home indicator) in canvas pixels of `canvas` drawn at `destination`.
    @MainActor
    private func hudSafeAreaInsets(in view: MTKView, destination: CGRect, canvas: HUDCanvas) -> HUDInsets {
        let insets = Self.drawableSafeAreaInsets(of: view)
        return HUDInsets.canvasInsets(
            top: insets.top, left: insets.left, bottom: insets.bottom, right: insets.right,
            drawableWidth: Double(view.drawableSize.width), drawableHeight: Double(view.drawableSize.height),
            destinationX: Double(destination.minX), destinationY: Double(destination.minY),
            destinationWidth: Double(destination.width), destinationHeight: Double(destination.height),
            canvasWidth: canvas.width, canvasHeight: canvas.height
        )
    }

    /// The view's safe area in drawable pixels: what the world camera clears
    /// and the HUD converts to canvas pixels.
    @MainActor
    private static func drawableSafeAreaInsets(of view: MTKView) -> FixtureViewport.Insets {
        let insets = view.safeAreaInsets
        return drawableSafeAreaInsets(boundsSize: view.bounds.size, drawableSize: view.drawableSize,
                                      top: Double(insets.top), left: Double(insets.left),
                                      bottom: Double(insets.bottom), right: Double(insets.right))
    }

    /// Safe-area insets in view points converted to drawable pixels (backing /
    /// content scale per axis: top and bottom by the height ratio, left and
    /// right by the width ratio). `.zero` for an empty view.
    static func drawableSafeAreaInsets(boundsSize: CGSize, drawableSize: CGSize,
                                       top: Double, left: Double,
                                       bottom: Double, right: Double) -> FixtureViewport.Insets {
        guard boundsSize.width > 0, boundsSize.height > 0 else { return .zero }
        let scaleX = Double(drawableSize.width / boundsSize.width)
        let scaleY = Double(drawableSize.height / boundsSize.height)
        return FixtureViewport.Insets(top: top * scaleY, left: left * scaleX,
                                      bottom: bottom * scaleY, right: right * scaleX)
    }

    /// Uploads a raster to a canvas-sized texture, resampling only if the raster
    /// size differs from the canvas (it matches whenever the canvas was published).
    private func uploadHUD(_ pixels: [UInt8], width: Int, height: Int, to texture: MTLTexture, canvas: HUDCanvas) {
        let upload: [UInt8]
        if width == canvas.width && height == canvas.height {
            upload = pixels
        } else {
            upload = Self.nearestNeighborScale(pixels: pixels, sourceWidth: max(1, width), sourceHeight: max(1, height),
                                               destinationWidth: canvas.width, destinationHeight: canvas.height)
        }
        guard upload.count >= canvas.width * canvas.height * 4 else {
            report("HUD raster is \(upload.count) bytes; expected \(canvas.width * canvas.height * 4) for the HUD canvas.")
            // A reused texture would otherwise show an older frame's HUD.
            Self.clearHUD(texture, canvas: canvas)
            return
        }
        upload.withUnsafeBytes { bytes in
            texture.replace(region: MTLRegionMake2D(0, 0, canvas.width, canvas.height),
                            mipmapLevel: 0, withBytes: bytes.baseAddress!,
                            bytesPerRow: canvas.width * 4)
        }
    }

    /// Fills a canvas-sized HUD texture with fully transparent pixels.
    private static func clearHUD(_ texture: MTLTexture, canvas: HUDCanvas) {
        let empty = [UInt8](repeating: 0, count: canvas.width * canvas.height * 4)
        empty.withUnsafeBytes { bytes in
            texture.replace(region: MTLRegionMake2D(0, 0, canvas.width, canvas.height),
                            mipmapLevel: 0, withBytes: bytes.baseAddress!,
                            bytesPerRow: canvas.width * 4)
        }
    }

    private func makeCanvasTexture(_ pixels: [UInt8], width: Int, height: Int, canvas: HUDCanvas) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: canvas.width, height: canvas.height, mipmapped: false
        )
        descriptor.usage = [MTLTextureUsage.shaderRead]
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            report("Could not create HUD canvas texture.")
            return nil
        }
        uploadHUD(pixels, width: width, height: height, to: texture, canvas: canvas)
        return texture
    }

    /// 1×1 fully transparent black texture for unused composite inputs.
    private var cachedBlankTexture: MTLTexture?
    private func blankTexture() -> MTLTexture? {
        if let cachedBlankTexture { return cachedBlankTexture }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false
        )
        descriptor.usage = [MTLTextureUsage.shaderRead]
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        var zero: UInt32 = 0
        texture.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &zero, bytesPerRow: 4)
        cachedBlankTexture = texture
        return texture
    }

    /// Fills `texture`, which has the size of a `WitchRasterizer` picture, with `picture`.
    private static func upload(_ picture: [UInt8], to texture: MTLTexture) {
        picture.withUnsafeBytes { bytes in
            texture.replace(region: MTLRegionMake2D(0, 0, WitchRasterizer.width, WitchRasterizer.height),
                            mipmapLevel: 0, withBytes: bytes.baseAddress!,
                            bytesPerRow: WitchRasterizer.width * 4)
        }
    }

    /// Copies every used slot of `figureLayer` into the frame's atlas and lists
    /// where to draw it; nil when Metal has no resources. Both resources exist in
    /// every lit frame, so the first creature does not create them mid-run.
    private func uploadFigures() -> (atlas: MTLTexture, instances: MTLBuffer)? {
        if figureLayer.droppedCount > 0, !didReportDroppedFigures {
            didReportDroppedFigures = true
            report("\(figureLayer.droppedCount) creature pictures do not fit into the figure atlas.")
        }
        let windows = figureLayer.windows
        highestFigureWindowCount = max(highestFigureWindowCount, windows.count)
        figureInstances.removeAll(keepingCapacity: true)
        for (slot, window) in windows.enumerated() {
            figureInstances.append(CreatureFigureInstance(column: Int32(window.column), row: Int32(window.row),
                                                          slot: UInt32(slot), padding: 0))
        }
        // A Metal buffer cannot be empty: without creatures this one is stored and not drawn.
        if windows.isEmpty { figureInstances.append(CreatureFigureInstance(column: -1, row: -1, slot: 0, padding: 0)) }

        let side = CreatureFigureLayer.pictureSide
        guard let atlas = lightingRing.texture(.figureAtlasTexture, width: side * Self.figureSlotsPerRow,
                                               height: Self.figureAtlasHeight(windowCount: highestFigureWindowCount),
                                               pixelFormat: .rgba8Unorm, usage: [.shaderRead]),
              let instances = lightingRing.buffer(.figureInstanceBuffer, holding: figureInstances) else { return nil }
        for slot in windows.indices {
            figureLayer.pixels(slot: slot).withUnsafeBytes { bytes in
                atlas.replace(region: MTLRegionMake2D(slot % Self.figureSlotsPerRow * side,
                                                      slot / Self.figureSlotsPerRow * side, side, side),
                              mipmapLevel: 0, withBytes: bytes.baseAddress!, bytesPerRow: side * 4)
            }
        }
        return (atlas, instances)
    }

    /// Pictures side by side in the figure atlas.
    private static let figureSlotsPerRow = 16

    /// Room for 256 pictures, doubled until `windowCount` fit: at most 4096 pixels
    /// for `CreatureFigureLayer.maximumWindowCount`.
    static func figureAtlasHeight(windowCount: Int) -> Int {
        var slotRows = 16
        while slotRows * figureSlotsPerRow < windowCount { slotRows *= 2 }
        return slotRows * CreatureFigureLayer.pictureSide
    }

    /// Draws base + HUD into `placement` (drawable pixels) with ambient=1.0,
    /// no light and no witch or hat. Returns whether the frame was committed for
    /// presentation; committing spends `permit`.
    @discardableResult
    private func drawCanvasQuad(into target: FrameTarget,
                                base: MTLTexture?, hud: MTLTexture?, placement: DisplayRect,
                                permit: FramePermit) -> Bool {
        guard let queue, let pipeline, let base, let hud, let blank = blankTexture(),
              failingStepForTesting != .commandBuffer,
              let commandBuffer = queue.makeCommandBuffer() else {
            report("Could not create Metal frame resources.")
            return false
        }
        let descriptor = Self.renderPass(for: target, clearColor: MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1))
        guard let encoder = failingStepForTesting == .renderEncoder
            ? nil : commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else {
            report("Could not create render encoder.")
            return false
        }
        encoder.setViewport(MTLViewport(originX: Double(placement.x), originY: Double(placement.y),
                                        width: Double(placement.width), height: Double(placement.height),
                                        znear: 0, zfar: 1))
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(base, index: 0)
        encoder.setFragmentTexture(blank, index: 1)
        encoder.setFragmentTexture(hud, index: 2)
        encoder.setFragmentTexture(blank, index: 3)
        encoder.setFragmentTexture(blank, index: 4)
        if let samplerState {
            encoder.setFragmentSamplerState(samplerState, index: 0)
        }
        if let lightSamplerState {
            encoder.setFragmentSamplerState(lightSamplerState, index: 1)
        }
        var ambient: Float = 1.0
        encoder.setFragmentBytes(&ambient, length: MemoryLayout<Float>.size, index: 0)
        // Pictures that start beyond the 1 x 1 grid: no pixel of the quad reads them.
        var offGrid = SIMD4<Float>(2, 2, 1, 1)
        encoder.setFragmentBytes(&offGrid, length: MemoryLayout<SIMD4<Float>>.size, index: 1)
        encoder.setFragmentBytes(&offGrid, length: MemoryLayout<SIMD4<Float>>.size, index: 2)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        target.finish(commandBuffer)
        observeFrameFailure(of: commandBuffer)
        permit.commit(commandBuffer)
        return true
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

    /// Call before `commit()`. A failed buffer is reported on the main queue.
    private func observeFrameFailure(of commandBuffer: MTLCommandBuffer) {
        // The completion thread only carries the weak reference to the main
        // queue; the renderer is not used before that hop.
        nonisolated(unsafe) weak let renderer = self
        commandBuffer.addCompletedHandler { completed in
            if let error = completed.error {
                let message = "Metal frame failed: \(error.localizedDescription)"
                DispatchQueue.main.async { renderer?.reportFrameFailureOnce(message) }
            }
        }
    }

    /// Main thread only. Logs the first failed command buffer so it reaches the
    /// process log; every failure still reaches the in-app error callback.
    private func reportFrameFailureOnce(_ message: String) {
        if !didLogFrameFailure {
            didLogFrameFailure = true
            NSLog("%@", message)
        }
        onError(message)
    }

    /// Rasterizes every chunk of `snapshot` inside `region` into the atlas,
    /// empty cells over `background`, and returns the uploaded positions.
    @discardableResult
    private func uploadVisibleChunks(of snapshot: SimulationSnapshot, in region: ChunkRegion,
                                     frame: UInt64, background: BackgroundBiomeSource) -> Set<ChunkPosition> {
        var uploaded: Set<ChunkPosition> = []
        for chunk in snapshot.fullChunks where region.contains(chunk.position) {
            atlas?.uploadChunk(pixels: FixturePixels.rasterizeChunk(chunk: chunk, frame: frame,
                                                                    background: background),
                               to: chunk.position)
            uploaded.insert(chunk.position)
        }
        return uploaded
    }

    /// Inputs that decide how a bundle reaches the chunk atlas. The biome
    /// background is not one of them: layer 1 is opaque and overwrites every
    /// atlas/base-seed pixel in the viewport; a cave biome changes only with a
    /// level change or a sanctuary tick restart (both reset here), and streamed
    /// chunk pixels are a pure function of cell and generator.
    struct AtlasSyncState: Equatable {
        var runGeneration: UInt64
        var seed: UInt64
        var level: Int
        var columns: Int
        var rows: Int
        var tick: UInt64
        var isSandbox: Bool
    }

    /// How `draw(in:)` brings the atlas up to date with a bundle.
    enum AtlasAction: Equatable {
        /// New atlas, every visible chunk rasterized from the full snapshot.
        case reset
        /// Same atlas, every visible chunk re-rasterized from the full snapshot.
        case refreshVisible
        /// Same atlas, the bundle's incremental snapshot applied.
        case incremental
        /// Nothing to apply.
        case keep
    }

    /// First match wins: no atlas or no previous sync resets; a new run
    /// generation, seed, level, viewport size, mode or an earlier tick resets;
    /// scenario playback keeps a held tick and otherwise refreshes the visible
    /// chunks (bundles skipped between draws carry no incremental snapshot);
    /// a run applies its incremental snapshot, or resets without one. A normal
    /// tick advance never resets.
    static func atlasAction(last: AtlasSyncState?, next: AtlasSyncState,
                            hasAtlas: Bool, hasIncremental: Bool) -> AtlasAction {
        guard hasAtlas, let last else { return .reset }
        if next.runGeneration != last.runGeneration || next.seed != last.seed || next.level != last.level
            || next.columns != last.columns || next.rows != last.rows || next.isSandbox != last.isSandbox
            || next.tick < last.tick {
            return .reset
        }
        if next.isSandbox {
            return next.tick == last.tick ? .keep : .refreshVisible
        }
        return hasIncremental ? .incremental : .reset
    }

    /// The world viewport for a drawable: scenario playback uses the scenario's
    /// fixed center and long edge, matching the headless showcase render; a run
    /// centers on `followCenter` with `FixtureViewport.longEdgeCells`. Both are
    /// clamped to `worldBounds`; a run's clamp also lets the camera run past a
    /// world edge by `safeAreaInsets` (drawable pixels) so the edge row clears
    /// the title bar or notch. Scenario playback keeps a zero inset for parity
    /// with the headless showcase render. Only this viewport changes framing:
    /// `RenderCamera.longEdgeCells` is unread and `LightingPass.projectionCamera`
    /// always writes the default 427.
    static func worldViewport(drawableSize: CGSize, followCenter: CellPosition,
                              sandbox: SandboxPlaybackState?,
                              worldBounds: FixtureViewport.CellRange?,
                              safeAreaInsets: FixtureViewport.Insets = .zero) -> FixtureViewport? {
        FixtureViewport(
            drawableWidth: Double(drawableSize.width),
            drawableHeight: Double(drawableSize.height),
            center: sandbox?.cameraCenter ?? followCenter,
            longEdgeCells: sandbox?.cameraLongEdgeCells ?? FixtureViewport.longEdgeCells,
            worldBounds: worldBounds,
            safeAreaInsets: sandbox == nil ? safeAreaInsets : .zero
        )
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

    private enum RendererError: LocalizedError {
        case message(String)
        var errorDescription: String? {
            switch self { case .message(let message): return message }
        }
    }

    /// The shared lighting source (include, `GPULight`, `noirpxLit`, and the
    /// `lightingCompute` kernel) followed by the app's own composite and
    /// material atlas shaders.
    private static let shader = LightingShaderSource.metal + appShaderBody

    private static let appShaderBody = """
    struct VertexOut { float4 position [[position]]; float2 uv; };
    vertex VertexOut vertexMain(uint id [[vertex_id]]) {
        float2 positions[] = { float2(-1, -1), float2(3, -1), float2(-1, 3) };
        float2 uvs[] = { float2(0, 1), float2(2, 1), float2(0, -1) };
        return { float4(positions[id], 0, 1), uvs[id] };
    }
    // The texel at `uv` of a WitchLayer picture, empty outside it, chosen as
    // WitchLayer.composite does: 4 texels per cell. `placement` is the picture's
    // top left cell, then the grid size.
    static float4 pictureTexel(texture2d<float> picture, float4 placement, float2 uv) {
        float2 texel = floor((uv * placement.zw - placement.xy) * 4.0 + \(WitchLayer.texelBias));
        float2 size = float2(picture.get_width(), picture.get_height());
        if (any(texel < 0.0) || any(texel >= size)) { return float4(0.0); }
        return picture.read(uint2(texel));
    }
    fragment float4 fragmentMain(VertexOut in [[stage_in]],
                                  texture2d<float> image [[texture(0)]],
                                  texture2d<float> light [[texture(1)]],
                                  texture2d<float> hud [[texture(2)]],
                                  texture2d<float> witchImage [[texture(3)]],
                                  texture2d<float> hatImage [[texture(4)]],
                                  constant float &ambient [[buffer(0)]],
                                  constant float4 &witch [[buffer(1)]],
                                  constant float4 &hat [[buffer(2)]],
                                  sampler smp [[sampler(0)]],
                                  sampler lightSmp [[sampler(1)]]) {
        float4 base = image.sample(smp, in.uv);
        float4 lightColor = light.sample(lightSmp, in.uv);
        float4 hudColor = hud.sample(smp, in.uv);
        // The witch over the cells, and a hat off her head over her. Texel alpha
        // is a class mark: 0 is empty, 128 of 255 glows, 255 is lit.
        float4 sprite = pictureTexel(hatImage, hat, in.uv);
        if (sprite.a == 0.0) { sprite = pictureTexel(witchImage, witch, in.uv); }
        if (sprite.a > 0.0) {
            base = float4(sprite.rgb, 1.0);
            if (sprite.a < 0.75) {
                lightColor.rgb = max(lightColor.rgb, NOIRPX_SELF_LIGHT_FLOOR);
            }
        }
        // Composite: light brightens the base up to its own colour (noirpxLit),
        // then the HUD is source-over blended unlit on top. The base alpha is a
        // lit flag, not coverage: 1 (255) is lit, 0 is drawn unlit at its own
        // colour (the exit marker's dashes); no other value is written.
        float3 lit = noirpxLit(base.rgb, lightColor.rgb, ambient);
        float3 world = base.a > 0.5 ? lit : base.rgb;
        float3 outColor = mix(world, hudColor.rgb, hudColor.a);
        return float4(clamp(outColor, 0.0, 1.0), 1.0);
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

    // Creature figures: one quad per window of CreatureFigureLayer, in slot order.
    struct FigureInstance { int column; int row; uint slot; uint padding; };
    struct FigureVertexOut {
        float4 position [[position]];
        float2 uv;
        float2 corner [[flat]];
        uint slot [[flat]];
    };
    // `uv` is that of vertexMain at the same place. The quad is one texel larger
    // than the picture on each side, so that rounding at its edge loses no pixel;
    // the fragment shader drops what lies outside.
    vertex FigureVertexOut figureVertex(uint id [[vertex_id]], uint index [[instance_id]],
                                        const device FigureInstance *instances [[buffer(0)]],
                                        constant float2 &grid [[buffer(1)]]) {
        float2 corners[] = { float2(0, 0), float2(1, 0), float2(0, 1), float2(1, 0), float2(1, 1), float2(0, 1) };
        FigureInstance instance = instances[index];
        float2 corner = float2(instance.column, instance.row);
        float2 uv = (corner - 0.25 + corners[id] * 16.5) / grid;
        return { float4(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0, 0, 1), uv, corner, instance.slot };
    }
    // Texel choice, glow floor, light and HUD are those of the witch in fragmentMain.
    fragment float4 figureFragment(FigureVertexOut in [[stage_in]],
                                   texture2d<float> atlas [[texture(0)]],
                                   texture2d<float> light [[texture(1)]],
                                   texture2d<float> hud [[texture(2)]],
                                   constant float &ambient [[buffer(0)]],
                                   constant float2 &grid [[buffer(1)]],
                                   sampler smp [[sampler(0)]],
                                   sampler lightSmp [[sampler(1)]]) {
        float2 texel = floor((in.uv * grid - in.corner) * 4.0 + \(WitchLayer.texelBias));
        if (any(texel < 0.0) || any(texel >= 64.0)) { discard_fragment(); return float4(0.0); }
        uint2 slotOrigin = uint2(in.slot % \(figureSlotsPerRow), in.slot / \(figureSlotsPerRow)) * 64;
        float4 figure = atlas.read(slotOrigin + uint2(texel));
        if (figure.a == 0.0) { discard_fragment(); return float4(0.0); }
        float3 lightColor = light.sample(lightSmp, in.uv).rgb;
        if (figure.a < 0.75) { lightColor = max(lightColor, NOIRPX_SELF_LIGHT_FLOOR); }
        float4 hudColor = hud.sample(smp, in.uv);
        float3 outColor = mix(noirpxLit(figure.rgb, lightColor, ambient), hudColor.rgb, hudColor.a);
        return float4(clamp(outColor, 0.0, 1.0), 1.0);
    }
    """
}

/// One quad of `figureVertex`, laid out as its `FigureInstance`.
private struct CreatureFigureInstance {
    /// Grid cell of the picture's top left corner; may lie outside the grid.
    var column, row: Int32
    var slot, padding: UInt32
}

// MARK: - GraphicsSettingsSink

@MainActor
extension MetalRenderer: GraphicsSettingsSink {}
