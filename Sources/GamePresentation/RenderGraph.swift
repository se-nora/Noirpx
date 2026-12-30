import Foundation
import SimulationCore

/// Ordered list of render passes, matching the default pipeline draw order.
/// Order must match FixturePixels.rasterizeFromRenderFrame for byte-for-byte parity.
public enum RenderLayer: CaseIterable, Sendable {
    case background
    case materials
    case projectiles
    case particles
    case bossAndPickups
    case lighting
    case ui

    public static var allCases: [RenderLayer] {
        [.background, .materials, .projectiles, .particles, .bossAndPickups, .lighting, .ui]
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
    /// 0...1. `RenderGraph.execute` has already applied it to projectile
    /// positions, so passes need not read it.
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
    /// With `previousFrame`, projectiles are drawn `interpolationAlpha` of the way
    /// from their previous to their current tick positions, and the wand light
    /// shines from the wand tip of the witch blended the same way
    /// (`EntityInterpolation.blend`); every other input comes from `frame`. No
    /// previous frame or an alpha of 1 draws `frame` exactly. The witch and the
    /// creatures are in no layer; `image` draws them.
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
    /// Order: background, materials, projectiles, particles, boss and pickups, lighting, ui.
    public static let defaultGraph = RenderGraph(passes: [
        BackgroundPass(),
        MaterialPass(),
        ProjectilePass(),
        ParticlePass(),
        BossAndPickupPass(),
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
    /// 3. Layers 2..<5 (projectiles, particles, boss and pickups), by
    ///    `compositeDynamicLayers`:
    ///    - Index 3 (particles): source-over alpha blend using pixel alpha.
    ///    - Others (projectiles index 2, boss and pickups index 4): opaque overwrite.
    ///    This preserves FixturePixels parity for debris, projectiles, boss and pickups.
    /// 4. Blast flash overlay: age-faded source-over of
    ///    `FixturePixels.blastFlashColor` onto the union of the flash cells
    ///    (`frame.blastFlash.cells`) and their shockwave rings, projected using
    ///    `camera`, each pixel blended once, by `FixturePixels.applyBlastFlash`.
    ///    Skipped when camera is nil or no flash is active.
    /// 5. Lighting layer (index 5): with `.lit(ambient:)`, applied by
    ///    `FixturePixels.applyLightMap`, the same formula as the Metal fragment
    ///    shader's `noirpxLit`. With `.unlit` (the default) it is skipped.
    /// 6. Exit band marker: `ExitBandMarker.draw` writes the dotted line on
    ///    `frame.exitBoundaryRow`, projected using `camera`, unlit and with
    ///    either lighting mode. Skipped when camera or the row is nil.
    /// 7. UI layer (index 6): opaque pixels overwrite, never lit (stub: all
    ///    transparent, no-op).
    ///
    /// The result has one pixel per cell and does not hold the witch and the
    /// creatures, which are drawn in quarter cells; `image` adds them.
    public static func composite(
        _ layers: [LayerOutput],
        viewport: FixtureViewport,
        frame: RenderFrame,
        camera: RenderCamera?,
        lighting: CompositeLighting = .unlit
    ) -> [UInt8] {
        compositeCells(layers, viewport: viewport, frame: frame, camera: camera, lighting: lighting).pixels
    }

    /// The complete lit picture at `width` x `height` RGBA pixels: the lit
    /// composite of `layers`, upscaled nearest, with the witch and then the
    /// creatures over it. Everything drawn after them hides or tints them, opaque
    /// UI cells included. `layers` is the output of `execute` for the same arguments;
    /// `previousFrame` and `interpolationAlpha` place them between two ticks.
    /// Without a snapshot she has no hazard marks.
    ///
    /// - Precondition: `layers` holds the lighting layer (index 5).
    public static func image(
        _ layers: [LayerOutput],
        viewport: FixtureViewport,
        frame: RenderFrame,
        camera: RenderCamera,
        snapshot: SimulationSnapshot?,
        ambient: Float,
        width: Int,
        height: Int,
        previousFrame: RenderFrame? = nil,
        interpolationAlpha: Float = 1
    ) -> [UInt8] {
        let cells = compositeCells(layers, viewport: viewport, frame: frame, camera: camera,
                                   lighting: .lit(ambient: ambient))
        let witch = witchLayer(layers, viewport: viewport, frame: frame, camera: camera, snapshot: snapshot,
                               flash: cells.flash, previousFrame: previousFrame,
                               interpolationAlpha: interpolationAlpha)
        let figures = figureLayer(layers, viewport: viewport, frame: frame, camera: camera, flash: cells.flash,
                                  previousFrame: previousFrame, interpolationAlpha: interpolationAlpha)
        var image = upscaleNearest(cells.pixels, fromWidth: viewport.columns, fromHeight: viewport.rows,
                                   toWidth: width, toHeight: height)
        witch.composite(onto: &image, width: width, height: height, lightMap: layers[5].pixels, ambient: ambient)
        figures.composite(onto: &image, width: width, height: height, lightMap: layers[5].pixels, ambient: ambient)
        return image
    }

    /// The witch of `frame` with everything in front of her resolved: hazard
    /// marks, dynamic layers, blast flash, exit band and opaque UI cells.
    static func witchLayer(
        _ layers: [LayerOutput],
        viewport: FixtureViewport,
        frame: RenderFrame,
        camera: RenderCamera,
        snapshot: SimulationSnapshot?,
        flash: BlastFlashCoverage?,
        previousFrame: RenderFrame? = nil,
        interpolationAlpha: Float = 1
    ) -> WitchLayer {
        var witch = WitchLayer()
        witch.draw(frame.drawnWitch(previous: previousFrame, alpha: interpolationAlpha),
                   cameraX: Int(camera.position.x.rounded()), cameraY: Int(camera.position.y.rounded()),
                   columns: viewport.columns, rows: viewport.rows)
        if let snapshot { witch.hideHazardMarks(in: snapshot, player: frame.playerPosition) }
        witch.applyDynamicLayers(layers)
        witch.applyFlash(flash)
        witch.hideExitDashes(boundaryRow: frame.exitBoundaryRow, tick: frame.tick)
        if layers.count > 6 { witch.hideOpaqueCells(of: layers[6]) }
        return witch
    }

    /// The creatures of `frame` with everything in front of them resolved: boss and
    /// pickups, blast flash, exit band and opaque UI cells. Projectiles and
    /// particles are behind them.
    static func figureLayer(
        _ layers: [LayerOutput],
        viewport: FixtureViewport,
        frame: RenderFrame,
        camera: RenderCamera,
        flash: BlastFlashCoverage?,
        previousFrame: RenderFrame? = nil,
        interpolationAlpha: Float = 1
    ) -> CreatureFigureLayer {
        var figures = CreatureFigureLayer()
        figures.draw(frame.drawnCreatures(previous: previousFrame, alpha: interpolationAlpha),
                     cameraX: Int(camera.position.x.rounded()), cameraY: Int(camera.position.y.rounded()),
                     columns: viewport.columns, rows: viewport.rows)
        if layers.count > 4 { figures.hideOpaqueCells(of: layers[4]) }
        figures.applyFlash(flash)
        figures.hideExitDashes(boundaryRow: frame.exitBoundaryRow, tick: frame.tick)
        if layers.count > 6 { figures.hideOpaqueCells(of: layers[6]) }
        return figures
    }

    /// `composite`, and the cells its blast flash blended, so that the witch
    /// gets the same flash.
    private static func compositeCells(
        _ layers: [LayerOutput],
        viewport: FixtureViewport,
        frame: RenderFrame,
        camera: RenderCamera?,
        lighting: CompositeLighting
    ) -> (pixels: [UInt8], flash: BlastFlashCoverage?) {
        let pixelCount = viewport.columns * viewport.rows
        guard pixelCount > 0, !layers.isEmpty else { return ([], nil) }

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

        // Step 3: projectiles, particles, boss and pickups (layers 2..<5).
        compositeDynamicLayers(layers, onto: &composite, pixelCount: pixelCount)
        // Step 3: blast flash overlay (age-faded source-over of existing pixels).
        var flash: BlastFlashCoverage?
        if let cam = camera {
            flash = FixturePixels.applyBlastFlash(
                frame.blastFlash,
                frameTick: frame.tick,
                to: &composite,
                columns: viewport.columns,
                rows: viewport.rows,
                cameraX: Int(cam.position.x.rounded()),
                cameraY: Int(cam.position.y.rounded())
            )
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

        return (composite, flash)
    }

    /// One colour channel of `source` over `destination`, in integers and
    /// truncated: `(source * alpha + destination * (255 - alpha)) / 255`.
    @inline(__always)
    static func sourceOver(_ source: UInt8, onto destination: UInt8, alpha: UInt8) -> UInt8 {
        UInt8((Int(source) * Int(alpha) + Int(destination) * (255 - Int(alpha))) / 255)
    }

    /// Composite the dynamic layers onto `rgba`, in order: projectiles (index 2),
    /// particles (index 3), boss and pickups (index 4). Layers missing from a
    /// shorter list are not drawn. Used by `composite` and by the Metal host's draw.
    ///
    /// - Projectiles, boss and pickups overwrite RGBA where their alpha is 255
    ///   and draw nothing at any other alpha.
    /// - Particles blend with their pixel alpha by `sourceOver`. Alpha 0 draws
    ///   nothing, 255 copies the colour, and every pixel drawn gets alpha 255.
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
                    let srcA = layer.pixels[p * 4 + 3]
                    if srcA == 0 { continue }
                    if srcA == 255 {
                        // Opaque fast path
                        rgba[p * 4]     = layer.pixels[p * 4]
                        rgba[p * 4 + 1] = layer.pixels[p * 4 + 1]
                        rgba[p * 4 + 2] = layer.pixels[p * 4 + 2]
                        rgba[p * 4 + 3] = 0xFF
                        continue
                    }
                    rgba[p * 4]     = sourceOver(layer.pixels[p * 4], onto: rgba[p * 4], alpha: srcA)
                    rgba[p * 4 + 1] = sourceOver(layer.pixels[p * 4 + 1], onto: rgba[p * 4 + 1], alpha: srcA)
                    rgba[p * 4 + 2] = sourceOver(layer.pixels[p * 4 + 2], onto: rgba[p * 4 + 2], alpha: srcA)
                    rgba[p * 4 + 3] = 0xFF
                }
            } else {
                // Projectiles, boss and pickups: opaque overwrite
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
