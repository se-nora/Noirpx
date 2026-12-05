import Foundation
import SimulationCore

/// Ordered list of render passes, matching the default pipeline draw order.
/// Order must match FixturePixels.rasterizeFromRenderFrame for byte-for-byte parity.
public enum RenderLayer: CaseIterable, Sendable {
    case background
    case materials
    case projectiles
    case particles
    case creatures
    case lighting
    case ui

    public static var allCases: [RenderLayer] {
        [.background, .materials, .projectiles, .particles, .creatures, .lighting, .ui]
    }
}

/// Whether `RenderGraph.composite` applies the lighting layer.
public enum CompositeLighting: Equatable, Sendable {
    /// Layer 5 is ignored; the caller lights the image elsewhere (the Metal
    /// fragment shader) or wants the unlit scene.
    case unlit
    /// Layer 5 multiplies the scene by `clamp(ambient + light, 0, maxBrightness)`
    /// after the blast flash and before the UI layer.
    case lit(ambient: Float)
}

/// A single render pass. Stateless and pure: reads RenderFrame + context,
/// produces a LayerOutput, never mutates the world.
public protocol RenderPass: Sendable {
    func execute(context: RenderContext, frame: RenderFrame) -> LayerOutput
}

/// Context passed to every render pass.
public struct RenderContext: @unchecked Sendable {
    public let viewport: FixtureViewport
    public let frameIndex: UInt64
    public let interpolationAlpha: Float
    /// The Metal device (nil in headless mode). Typed as Any? so GamePresentation
    /// does not need to import Metal.
    public let device: Any?
    /// Camera used for world-to-pixel projection.
    public let camera: RenderCamera?
    /// Optional simulation snapshot for material rasterization.
    public let snapshot: SimulationSnapshot?

    public init(
        viewport: FixtureViewport,
        frameIndex: UInt64,
        interpolationAlpha: Float = 0,
        device: Any? = nil,
        camera: RenderCamera? = nil,
        snapshot: SimulationSnapshot? = nil
    ) {
        self.viewport = viewport
        self.frameIndex = frameIndex
        self.interpolationAlpha = interpolationAlpha
        self.device = device
        self.camera = camera
        self.snapshot = snapshot
    }
}

/// Output of a single render pass.
public struct LayerOutput: Sendable {
    /// RGBA pixel buffer, viewport.columns × viewport.rows × 4 bytes.
    /// Pixels the pass drew have alpha=255; untouched pixels have alpha=0.
    public let pixels: [UInt8]
    public let renderedChunks: Int
    public let drawCalls: Int

    public init(pixels: [UInt8], renderedChunks: Int = 0, drawCalls: Int = 0) {
        self.pixels = pixels
        self.renderedChunks = renderedChunks
        self.drawCalls = drawCalls
    }
}

/// Ordered render graph. Executes passes in order.
///
/// Immutable: `execute` is a pure function of (passes, frame, viewport, camera, snapshot)
/// and returns only layer outputs. The final composite is produced by the static
/// `composite(_:viewport:frame:camera:lighting:)` function, which the caller invokes
/// explicitly. No mutable stored state, safe for concurrent use.
public final class RenderGraph: Sendable {
    public let passes: [RenderPass]

    public init(passes: [RenderPass]) {
        self.passes = passes
    }

    /// Executes all passes in order and returns individual layer outputs.
    /// Does not composite; call `composite(_:viewport:frame:camera:lighting:)` on the result.
    /// Set `includeLighting` to false when the host generates the light layer on GPU.
    public func execute(
        frame: RenderFrame,
        viewport: FixtureViewport,
        camera: RenderCamera? = nil,
        snapshot: SimulationSnapshot? = nil,
        includeLighting: Bool = true
    ) -> [LayerOutput] {
        let context = RenderContext(
            viewport: viewport,
            frameIndex: frame.tick,
            interpolationAlpha: 0,
            device: nil,
            camera: camera,
            snapshot: snapshot
        )
        var outputs: [LayerOutput] = []
        for pass in passes {
            let output: LayerOutput
            if !includeLighting, pass is LightingPass {
                output = LayerOutput(
                    pixels: [UInt8](repeating: 0, count: viewport.columns * viewport.rows * 4),
                    drawCalls: frame.lightSources.count
                )
            } else {
                output = pass.execute(context: context, frame: frame)
            }
            outputs.append(output)
        }
        return outputs
    }

    /// Headless entry point: runs the full graph without any MTLDevice.
    /// Returns per-pass layer outputs for validation.
    public static func executeHeadless(
        frame: RenderFrame,
        viewport: FixtureViewport,
        camera: RenderCamera? = nil,
        snapshot: SimulationSnapshot? = nil
    ) -> [LayerOutput] {
        defaultGraph.execute(frame: frame, viewport: viewport, camera: camera, snapshot: snapshot)
    }

    /// The default graph: 7 passes replicating the current pipeline.
    /// Order: background, materials, projectiles, particles, creatures, lighting, ui.
    public static let defaultGraph = RenderGraph(passes: [
        BackgroundPass(),
        MaterialPass(),
        ProjectilePass(),
        ParticlePass(),
        CreaturePass(),
        LightingPass(),
        UIPass()
    ])

    // MARK: - Composite

    /// Composite layer outputs into a final RGBA buffer. With `.lit(ambient:)`
    /// the result matches the MetalRenderer image: the scene multiplied by
    /// `clamp(ambient + light, 0, maxBrightness)` with the UI drawn unlit on top.
    ///
    /// Composite steps, in order:
    /// 1. Background layer (index 0) seeds the buffer — fully opaque clear color.
    /// 2. Layer 1 (materials): opaque overwrite.
    /// 3. Layers 2..<5 (projectiles, particles, creatures):
    ///    - Index 3 (particles): source-over alpha blend using pixel alpha.
    ///    - Others (projectiles index 2, creatures index 4): opaque overwrite.
    ///    This preserves FixturePixels parity for debris/projectiles/creatures.
    /// 4. Blast flash overlay: alpha-blended fire color over existing pixels at
    ///    `frame.blastFlash.cells`, projected using `camera`. Matches the blast flash
    ///    block in FixturePixels.rasterizeFromRenderFrame. Skipped when camera is nil
    ///    or no flash is active.
    /// 5. Lighting layer (index 5): with `.lit(ambient:)`, applied by
    ///    `FixturePixels.applyLightMap`, the same formula as the Metal fragment
    ///    shader's `noirpxLit`. With `.unlit` (the default) it is skipped.
    /// 6. UI layer (index 6): opaque pixels overwrite, never lit (stub: all
    ///    transparent, no-op).
    public static func composite(
        _ layers: [LayerOutput],
        viewport: FixtureViewport,
        frame: RenderFrame,
        camera: RenderCamera?,
        lighting: CompositeLighting = .unlit
    ) -> [UInt8] {
        let pixelCount = viewport.columns * viewport.rows
        guard pixelCount > 0, !layers.isEmpty else { return [] }

        // Step 1: background (fully opaque clear color).
        var composite = layers[0].pixels
        if composite.count < pixelCount * 4 {
            composite = [UInt8](repeating: 0, count: pixelCount * 4)
        }

        // Step 2: layer 1 (materials) — opaque overwrite.
        if layers.count > 1 {
            let layer = layers[1]
            for p in 0..<pixelCount {
                if layer.pixels[p * 4 + 3] == 255 {
                    composite[p * 4]     = layer.pixels[p * 4]
                    composite[p * 4 + 1] = layer.pixels[p * 4 + 1]
                    composite[p * 4 + 2] = layer.pixels[p * 4 + 2]
                    composite[p * 4 + 3] = layer.pixels[p * 4 + 3]
                }
            }
        }

        // Step 3: layers 2..<5 — projectiles (2), particles (3), creatures (4).
        // Particles layer (index 3) uses source-over blend; others opaque overwrite.
        for i in 2..<min(layers.count, 5) {
            let layer = layers[i]
            if i == 3 {
                // Particles layer: alpha blend
                blendParticleLayerOver(&composite, layer: layer, pixelCount: pixelCount)
            } else {
                // Projectiles/creatures: opaque overwrite
                for p in 0..<pixelCount {
                    if layer.pixels[p * 4 + 3] == 255 {
                        composite[p * 4]     = layer.pixels[p * 4]
                        composite[p * 4 + 1] = layer.pixels[p * 4 + 1]
                        composite[p * 4 + 2] = layer.pixels[p * 4 + 2]
                        composite[p * 4 + 3] = layer.pixels[p * 4 + 3]
                    }
                }
            }
        }
        // Step 3: blast flash overlay (alpha-blended over existing pixels).
        // Matches FixturePixels.rasterizeFromRenderFrame blast flash block.
        let flashColor = FixturePixels.materialColor(.fire)
        let flashAge = Int(frame.tick) - Int(frame.blastFlash.tick)
        let flashTtl = Int(BlastFlash.maxLifetimeTicks)
        if flashAge >= 0, flashAge < flashTtl, !frame.blastFlash.cells.isEmpty,
           let cam = camera {
            let alpha: UInt8 = UInt8(255 * (flashTtl - flashAge) / flashTtl)
            let inv = 255 - Int(alpha)
            let fr = Int(flashColor & 0xFF)
            let fg = Int((flashColor >> 8) & 0xFF)
            let fb = Int((flashColor >> 16) & 0xFF)
            let shockwaveRadius = Float(flashAge) * 8.0
            let camX = Int(cam.position.x.rounded())
            let camY = Int(cam.position.y.rounded())
            for cell in frame.blastFlash.cells {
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

        // Step 4: lighting (layer 5), after the blast flash and before the UI.
        if case .lit(let ambient) = lighting {
            precondition(layers.count > 5 && layers[5].pixels.count >= pixelCount * 4)
            FixturePixels.applyLightMap(
                to: &composite,
                lightMap: layers[5].pixels,
                width: viewport.columns,
                height: viewport.rows,
                ambient: ambient
            )
        }

        // Step 5: UI — opaque pixels overwrite (stub: all transparent, no-op).
        if layers.count > 6 {
            let uiLayer = layers[6]
            for p in 0..<pixelCount {
                if uiLayer.pixels[p * 4 + 3] == 255 {
                    composite[p * 4]     = uiLayer.pixels[p * 4]
                    composite[p * 4 + 1] = uiLayer.pixels[p * 4 + 1]
                    composite[p * 4 + 2] = uiLayer.pixels[p * 4 + 2]
                    composite[p * 4 + 3] = uiLayer.pixels[p * 4 + 3]
                }
            }
        }

        return composite
    }

    /// Source-over alpha blend for particle layer: dst = (src * srcA + dst * (255 - srcA)) / 255.
    /// srcAlpha is layer.pixels[p*4+3]. All math in integer domain for determinism.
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
