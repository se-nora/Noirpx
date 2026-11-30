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
    private let onFPS: (Double) -> Void
    private let onRenderedChunks: (Int) -> Void
    private let onError: (String) -> Void
    private let onViewport: (FixtureViewport) -> Void
    private let onRasterizeTime: (UInt64) -> Void
    private let onLightMapTime: (UInt64) -> Void
    private let onFrameTime: (UInt64) -> Void
    private var lastDrawableSize: CGSize?
    private var lastRenderedChunks: Int?
    private var fpsStart = ProcessInfo.processInfo.systemUptime
    private var frameCount = 0
    private var lastFrameStart: Double?
    var worldBounds: FixtureViewport.CellRange? = nil

    // Weak reference to GameModel for CameraState and renderFrame access
    private weak var gameModel: GameModel?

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

    func setGameModel(_ gameModel: GameModel) {
        self.gameModel = gameModel
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        // NSLog("[MetalRenderer.draw] called, drawableSize=%fx%f", view.drawableSize.width, view.drawableSize.height)
        let frameStart = ProcessInfo.processInfo.systemUptime

        // Record frame interval
        let frameIntervalUs: UInt64?
        if let last = lastFrameStart {
            frameIntervalUs = UInt64((frameStart - last) * 1_000_000)
        } else {
            frameIntervalUs = nil
        }
        lastFrameStart = frameStart

        guard let gameModel = gameModel,
              let bundle = gameModel.currentBundle,
              let renderFrame = bundle.renderFrame else {
            if let interval = frameIntervalUs { onFrameTime(interval) }
            return
        }

        // Update camera state from simulation and display time
        gameModel.updateCameraState(renderFrame: renderFrame, displayTime: frameStart)
        let cameraState = gameModel.cameraState

        let cameraCenter = gameModel.renderCameraCenter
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
        // NSLog("[MetalRenderer] viewport: x=%.1f y=%.1f w=%.1f h=%.1f cols=%d rows=%d center=(%d,%d) drawable=(%.0f,%.0f) cameraTarget=(%d,%d)", viewport.x, viewport.y, viewport.width, viewport.height, viewport.columns, viewport.rows, viewport.center.x, viewport.center.y, view.drawableSize.width, view.drawableSize.height, renderFrame.cameraTarget.x, renderFrame.cameraTarget.y)
        // NSLog("[MetalRenderer] cameraState pos=(%.2f,%.2f) target=(%.2f,%.2f)", cameraState.currentPosition.x, cameraState.currentPosition.y, cameraState.targetPosition.x, cameraState.targetPosition.y)
        // for ls in renderFrame.lightSources {
        //     NSLog("[MetalRenderer] light: id=%llu type=%@ pos=(%d,%d) color=(%.2f,%.2f,%.2f) int=%.2f r=%.1f", ls.id, ls.type.rawValue, ls.position.x, ls.position.y, ls.color.x, ls.color.y, ls.color.z, ls.intensity, ls.radius)
        // }

        if lastDrawableSize != view.drawableSize {
            lastDrawableSize = view.drawableSize
            DispatchQueue.main.async { [onViewport] in onViewport(viewport) }
        }

        guard let queue, let pipeline,
              let drawable = view.currentDrawable,
              let descriptor = view.currentRenderPassDescriptor else { return }

        let textureDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: viewport.columns, height: viewport.rows, mipmapped: false
        )
        textureDescriptor.usage = [.shaderRead]
        guard let texture = device.makeTexture(descriptor: textureDescriptor),
              let lightTexture = device.makeTexture(descriptor: textureDescriptor),
              let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: descriptor) else {
            report("Could not create Metal frame resources.")
            return
        }

        // Execute render graph (replaces inline rasterize + light map)
        let rasterStart = ProcessInfo.processInfo.systemUptime
        let camera = RenderCamera(
            position: gameModel.cameraState.currentPosition,
            columns: viewport.columns,
            rows: viewport.rows,
            longEdgeCells: FixtureViewport.longEdgeCells
        )
        let graph = RenderGraph.defaultGraph
        var layers = graph.execute(
            frame: renderFrame,
            viewport: viewport,
            camera: camera,
            snapshot: bundle.snapshot
        )
        let lightStart = ProcessInfo.processInfo.systemUptime

        let composite = RenderGraph.composite(layers, viewport: viewport, frame: renderFrame, camera: camera)
        composite.withUnsafeBytes { bytes in
            texture.replace(region: MTLRegionMake2D(0, 0, viewport.columns, viewport.rows),
                            mipmapLevel: 0, withBytes: bytes.baseAddress!,
                            bytesPerRow: viewport.columns * 4)
        }

        // Light map from RenderFrame's lightSources (use camera position to match rasterization)
        let lightPixels = FixturePixels.lightMapFromRenderFrame(renderFrame: renderFrame, viewport: viewport, camera: camera)
        let lightEnd = ProcessInfo.processInfo.systemUptime
        lightPixels.withUnsafeBytes { bytes in
            lightTexture.replace(region: MTLRegionMake2D(0, 0, viewport.columns, viewport.rows),
                                 mipmapLevel: 0, withBytes: bytes.baseAddress!,
                                 bytesPerRow: viewport.columns * 4)
        }

        // Per-frame telemetry callbacks
        //   onFrameTime     — total frame interval (wall clock between draw calls)
        //   onRasterizeTime — render graph pass execution (rasterStart → lightStart)
        //   onLightMapTime  — light map generation + texture upload (lightStart → lightEnd)
        //   onRenderedChunks — chunks actually drawn by MaterialPass (LayerOutput.renderedChunks),
        //                     reported when it changes (see end of draw)
        //   onFPS / onViewport / onError — unchanged from original implementation
        let rasterMicros = UInt64((lightStart - rasterStart) * 1_000_000)
        let lightMicros = UInt64((lightEnd - lightStart) * 1_000_000)
        if let interval = frameIntervalUs { onFrameTime(interval) }
        onRasterizeTime(rasterMicros)
        onLightMapTime(lightMicros)

        encoder.setViewport(MTLViewport(originX: viewport.x, originY: viewport.y,
                                        width: viewport.width, height: viewport.height, znear: 0, zfar: 1))
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(texture, index: 0)
        encoder.setFragmentTexture(lightTexture, index: 1)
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
        if lastRenderedChunks != layers[1].renderedChunks {
            let count = layers[1].renderedChunks
            lastRenderedChunks = count
            DispatchQueue.main.async { [onRenderedChunks] in onRenderedChunks(count) }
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
        float2 uvs[] = { float2(0, 1), float2(2, 1), float2(0, -1) };
        return { float4(positions[id], 0, 1), uvs[id] };
    }
    fragment float4 fragmentMain(VertexOut in [[stage_in]],
                                  texture2d<float> image [[texture(0)]],
                                  texture2d<float> light [[texture(1)]],
                                  constant float &ambient [[buffer(0)]],
                                  constexpr sampler smp [[sampler(0)]]) {
        float4 base = image.sample(smp, in.uv);
        float4 lightColor = light.sample(smp, in.uv);
        float3 outColor = base.rgb * ambient + lightColor.rgb;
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
        constexpr sampler smp [[sampler(0)]]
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
}