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
    /// Where this display frame sits between the previous tick (0) and the
    /// current tick (1); 1 draws everything at the current tick. Clamped to
    /// 0...1. `RenderGraph.execute` has already applied it to creature and
    /// projectile positions, so passes need not read it.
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
        interpolationAlpha: Float = 1,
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
/// Immutable: `execute` is a pure function of (passes, frame, viewport, camera, snapshot,
/// previous frame, interpolation alpha) and returns only layer outputs. The final composite is produced by the static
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
    /// With `previousFrame`, creatures and projectiles are drawn `interpolationAlpha`
    /// of the way from their previous to their current tick positions
    /// (`EntityInterpolation.blend`); every other input comes from `frame`. No
    /// previous frame or an alpha of 1 draws `frame` exactly.
    public func execute(
        frame: RenderFrame,
        viewport: FixtureViewport,
        camera: RenderCamera? = nil,
        snapshot: SimulationSnapshot? = nil,
        includeLighting: Bool = true,
        previousFrame: RenderFrame? = nil,
        interpolationAlpha: Float = 1
    ) -> [LayerOutput] {
        let drawnFrame = EntityInterpolation.blend(previous: previousFrame, current: frame, alpha: interpolationAlpha)
        let context = RenderContext(
            viewport: viewport,
            frameIndex: frame.tick,
            interpolationAlpha: EntityInterpolation.clampedAlpha(interpolationAlpha),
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
                output = pass.execute(context: context, frame: drawnFrame)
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
    /// 3. Layers 2..<5 (projectiles, particles, creatures), by
    ///    `compositeDynamicLayers`:
    ///    - Index 3 (particles): source-over alpha blend using pixel alpha.
    ///    - Others (projectiles index 2, creatures index 4): opaque overwrite.
    ///    This preserves FixturePixels parity for debris/projectiles/creatures.
    /// 4. Blast flash overlay: age-faded source-over of
    ///    `FixturePixels.blastFlashColor` onto the existing pixels at
    ///    `frame.blastFlash.cells`, projected using `camera`. Matches the blast flash
    ///    block in FixturePixels.rasterizeFromRenderFrame. Skipped when camera is nil
    ///    or no flash is active.
    /// 5. Lighting layer (index 5): with `.lit(ambient:)`, applied by
    ///    `FixturePixels.applyLightMap`, the same formula as the Metal fragment
    ///    shader's `noirpxLit`. With `.unlit` (the default) it is skipped.
    /// 6. Exit band marker: `ExitBandMarker.draw` writes the dotted line on
    ///    `frame.exitBoundaryRow`, projected using `camera`, unlit and with
    ///    either lighting mode. Skipped when camera or the row is nil.
    /// 7. UI layer (index 6): opaque pixels overwrite, never lit (stub: all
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

        // Step 3: projectiles, particles and creatures (layers 2..<5).
        compositeDynamicLayers(layers, onto: &composite, pixelCount: pixelCount)
        // Step 3: blast flash overlay (age-faded source-over of existing pixels).
        // Matches FixturePixels.rasterizeFromRenderFrame blast flash block.
        if let fade = FixturePixels.blastFlashFade(frameTick: frame.tick, flashTick: frame.blastFlash.tick),
           !frame.blastFlash.cells.isEmpty,
           let cam = camera {
            let shockwaveRadius = Float(fade.age) * 8.0
            let camX = Int(cam.position.x.rounded())
            let camY = Int(cam.position.y.rounded())
            for cell in frame.blastFlash.cells {
                let cx = cell.x - camX + viewport.columns / 2
                let cy = viewport.rows / 2 - 1 - cell.y + camY
                guard (0..<viewport.columns).contains(cx), (0..<viewport.rows).contains(cy) else { continue }
                let index = cy * viewport.columns + cx
                FixturePixels.blendBlastFlash(rgba: &composite, pixel: index, alpha: fade.alpha)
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
                            FixturePixels.blendBlastFlash(rgba: &composite, pixel: rindex, alpha: fade.alpha)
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

        // Exit band marker: after lighting so its colour stays fixed in the dark,
        // before the UI so the UI wins. Drawn under `.unlit` too.
        if let cam = camera {
            ExitBandMarker.draw(
                into: &composite,
                columns: viewport.columns,
                rows: viewport.rows,
                boundaryRow: frame.exitBoundaryRow,
                tick: frame.tick,
                cameraX: Int(cam.position.x.rounded()),
                cameraY: Int(cam.position.y.rounded())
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

    /// Composite the dynamic layers onto `rgba`, in order: projectiles (index 2),
    /// particles (index 3), creatures (index 4). Layers missing from a shorter
    /// list are not drawn. Used by `composite` and by the Metal host's draw.
    ///
    /// - Projectiles and creatures overwrite RGBA where their alpha is 255 and
    ///   draw nothing at any other alpha.
    /// - Particles blend source-over with their pixel alpha `a`, in integers and
    ///   truncated: `(src * a + dst * (255 - a)) / 255`. Alpha 0 draws nothing,
    ///   255 copies the colour, and every pixel drawn gets alpha 255.
    ///
    /// - Precondition: `layers` holds at least layers 0 and 1; `rgba` and each
    ///   composited layer hold at least `pixelCount * 4` bytes.
    public static func compositeDynamicLayers(
        _ layers: [LayerOutput],
        onto rgba: inout [UInt8],
        pixelCount: Int
    ) {
        for i in 2..<min(layers.count, 5) {
            let layer = layers[i]
            if i == 3 {
                // Particles: alpha blend
                for p in 0..<pixelCount {
                    let srcA = Int(layer.pixels[p * 4 + 3])
                    if srcA == 0 { continue }
                    if srcA == 255 {
                        // Opaque fast path
                        rgba[p * 4]     = layer.pixels[p * 4]
                        rgba[p * 4 + 1] = layer.pixels[p * 4 + 1]
                        rgba[p * 4 + 2] = layer.pixels[p * 4 + 2]
                        rgba[p * 4 + 3] = 0xFF
                        continue
                    }
                    let inv = 255 - srcA
                    let sr = Int(layer.pixels[p * 4])
                    let sg = Int(layer.pixels[p * 4 + 1])
                    let sb = Int(layer.pixels[p * 4 + 2])
                    let dr = Int(rgba[p * 4])
                    let dg = Int(rgba[p * 4 + 1])
                    let db = Int(rgba[p * 4 + 2])
                    rgba[p * 4]     = UInt8((sr * srcA + dr * inv) / 255)
                    rgba[p * 4 + 1] = UInt8((sg * srcA + dg * inv) / 255)
                    rgba[p * 4 + 2] = UInt8((sb * srcA + db * inv) / 255)
                    rgba[p * 4 + 3] = 0xFF
                }
            } else {
                // Projectiles/creatures: opaque overwrite
                for p in 0..<pixelCount {
                    if layer.pixels[p * 4 + 3] == 255 {
                        rgba[p * 4]     = layer.pixels[p * 4]
                        rgba[p * 4 + 1] = layer.pixels[p * 4 + 1]
                        rgba[p * 4 + 2] = layer.pixels[p * 4 + 2]
                        rgba[p * 4 + 3] = layer.pixels[p * 4 + 3]
                    }
                }
            }
        }
    }
}
