import Foundation
import SimulationCore

/// Builds the deterministic CPU light map used by the headless renderer and the
/// Metal fallback.
///
/// Lighting model, shared operation for operation with the Metal
/// `lightingCompute` kernel in `LightingShaderSource`:
/// - Each material has presentation-only `MaterialOptics`: a penetration depth
///   and a per-cell RGB transmission `T`, stored in the attenuation mask as
///   `1 / penetrationDepth` and the absorption `-ln T` per channel
///   (`LightAttenuationMask`). Along a ray from the light to a texel centre,
///   including the target cell and excluding the light's own cell, the walk
///   accumulates the effective depth `D = sum(pathLengthInCell / penetrationDepth)`
///   and the optical depth `tau = sum(pathLengthInCell * absorption)` per
///   channel. Transmission is `1 / (1 + D^2) * exp(-tau)` per channel and drops
///   to 0 in every channel once `1 / (1 + D^2)` would fall below
///   `transmissionCutoff`.
/// - A light with `shadowSoftness > 0` is a disc of that radius; transmission
///   is the per-channel average over `shadowSampleCount` fixed Vogel-disc ray
///   origins, so penumbrae widen with softness and with distance from the
///   occluder.
/// - Point lights stay at full intensity through their radius, then fade with a
///   smoothstep to zero at twice that radius, measured from the light centre.
/// - On a surface texel of the glint mask (`LightGlintMask`), each light also
///   adds its arriving light times the Schlick reflectance at the angle between
///   the surface normal and the light, the material's `reflectionTint`, and
///   `glintStrength`.
/// - Each RGB channel of an emitting cell's texel (`FixturePixels.emissiveLight`
///   of the snapshot cell, flagged in the glint mask) is clamped to 0...1 and
///   raised to at least `selfLightFloor`, whatever the light list holds.
/// - The light map holds light only; the composite multiplies the base colour
///   by `clamp(ambient + light, 0, maxBrightness)`.
public struct LightingPass: RenderPass {
    public init() {}

    /// Render-graph light layer. It passes no residency mask (an absent chunk
    /// counts as air for the glint), which is safe because production never
    /// lights through this pass: `MetalRenderer` runs the graph with
    /// `includeLighting: false` and builds its masks with
    /// `bundle.residentChunks` itself.
    public func execute(context: RenderContext, frame: RenderFrame) -> LayerOutput {
        let camera = Self.projectionCamera(for: context.camera, viewport: context.viewport)

        let lightBytes = Self.lightMap(
            lightSources: frame.lightSources,
            snapshot: context.snapshot,
            viewport: context.viewport,
            camera: camera
        )
        return LayerOutput(pixels: lightBytes, renderedChunks: 0, drawCalls: frame.lightSources.count)
    }

    // MARK: - Shared constants (interpolated into LightingShaderSource.metal)

    /// Rays averaged per soft-shadow sample; changing it regenerates the disc
    /// for both the CPU light map and the Metal kernel.
    public static let shadowSampleCount = 4

    /// Unit-radius Vogel (golden-angle) disc: offset k sits at radius
    /// `sqrt((k + 0.5) / N)` and angle `k * 2.399963229728653`. Computed once in
    /// Double and stored as Float, the precision both paths use.
    public static let shadowDiscOffsets: [SIMD2<Float>] = (0..<shadowSampleCount).map { index in
        let radius = ((Double(index) + 0.5) / Double(shadowSampleCount)).squareRoot()
        let angle = Double(index) * 2.399963229728653
        return SIMD2<Float>(Float(radius * cos(angle)), Float(radius * sin(angle)))
    }

    /// Transmission below this value is treated as full shadow.
    public static let transmissionCutoff: Float = 0.001

    /// Effective depth at which `1 / (1 + D^2)` reaches `transmissionCutoff`;
    /// rays stop walking once their accumulated depth reaches it.
    public static let maxEffectiveDepth: Float = (1 / transmissionCutoff - 1).squareRoot()

    /// Upper bound of the composite light factor: a fully lit cell shows its
    /// unlit base colour and is never pushed past it.
    public static let maxBrightness: Float = 1

    /// Scale of the glint term (the Fresnel reflection of each light on a
    /// surface texel of `LightGlintMask`); 0 turns the glint off.
    public static let glintStrength: Float = 1

    /// Light-map value each RGB channel of an emitting cell's texel is raised
    /// to (flag `LightGlintMask.selfLightFloorFlag`), so a glowing cell stays
    /// readable where no light reaches it. 0.5 rounds to byte 128.
    public static let selfLightFloor: Float = 0.5

    /// Ray-walk sentinel for an axis the ray does not move along.
    static let rayInfinity: Float = 1e30

    /// Rows per parallel lighting-mask band.
    private static let bandRows = 8

    /// Material-grid value of a cell whose material is unknown: out of the
    /// world, or in a chunk outside the residency mask.
    private static let unknownCell: UInt8 = 0xFF

    /// Camera convention shared by the CPU light map, attenuation mask, and Metal inputs.
    public static func projectionCamera(
        for camera: RenderCamera?,
        viewport: FixtureViewport
    ) -> RenderCamera {
        let sourcePosition = camera?.position ?? SIMD2<Float>(
            Float(viewport.center.x),
            Float(viewport.center.y)
        )
        return RenderCamera(
            position: SIMD2<Float>(
                Float(sourcePosition.x.rounded()),
                Float(sourcePosition.y.rounded())
            ),
            zoom: camera?.zoom ?? 1,
            columns: viewport.columns,
            rows: viewport.rows,
            longEdgeCells: FixtureViewport.longEdgeCells
        )
    }

    /// Per-texel `MaterialOptics.maskTexel` of each cell (layout in
    /// `LightAttenuationMask`), without a residency mask: `lightMasks(...).attenuation`.
    public static func lightAttenuationMask(
        snapshot: SimulationSnapshot,
        viewport: FixtureViewport,
        camera: RenderCamera? = nil
    ) -> [LightAttenuationMask.Texel] {
        lightMasks(snapshot: snapshot, viewport: viewport, camera: camera, residentChunks: nil).attenuation
    }

    /// The attenuation and glint masks of the viewport, built in one pass over
    /// the snapshot.
    ///
    /// Attenuation: the `MaterialOptics.maskTexel` of each cell. Cells outside
    /// the simulation bounds or not loaded in the snapshot get the zero texel
    /// (clear, untinted); so does everything outside the viewport, which the
    /// mask does not cover. `residentChunks` never changes it.
    ///
    /// Glint (layout in `LightGlintMask`): a texel is a surface when its cell
    /// reflects (non-zero `reflectionTint`), it is not on the mask's border,
    /// none of its 8 neighbours is unknown, at least one edge neighbour is
    /// clear, and the raw normal is not (0, 0). A cell is unknown when it lies
    /// outside `Simulation.coordinateBounds`, or when `residentChunks` is given
    /// and does not hold its chunk; unknown never counts as clear. Nil
    /// `residentChunks` means a world without a residency mask, where an
    /// absent chunk is air.
    ///
    /// Self-light floor: every known cell (in bounds, and resident when
    /// `residentChunks` is given) whose `FixturePixels.emissiveLight` is
    /// non-nil, pitch and oil counted as burning from their thermal state, sets
    /// `LightGlintMask.selfLightFloorFlag`, border texels included. Unknown
    /// cells get no floor.
    public static func lightMasks(
        snapshot: SimulationSnapshot,
        viewport: FixtureViewport,
        camera: RenderCamera? = nil,
        residentChunks: Set<ChunkPosition>?
    ) -> (attenuation: [LightAttenuationMask.Texel], glint: [LightGlintMask.Texel]) {
        precondition(Material.allCases.count < Int(unknownCell), "material raw values must stay below the unknown marker")
        let width = viewport.columns
        let height = viewport.rows
        let projection = projectionCamera(for: camera, viewport: viewport)
        let cameraX = Int(projection.position.x)
        let cameraY = Int(projection.position.y)
        var attenuation = [LightAttenuationMask.Texel](repeating: .zero, count: width * height)
        var materials = [UInt8](repeating: unknownCell, count: width * height)
        var emitters = [Bool](repeating: false, count: width * height)
        var glint = LightGlintMask.empty(width: width, height: height)
        let bandCount = (height + bandRows - 1) / bandRows
        let texels = MaterialOptics.maskTexels

        // Rows are independent reads of the immutable snapshot; bands write
        // disjoint rows, so the parallel result equals a serial pass.
        attenuation.withUnsafeMutableBufferPointer { attenuationBuffer in
            materials.withUnsafeMutableBufferPointer { materialBuffer in
                emitters.withUnsafeMutableBufferPointer { emitterBuffer in
                    nonisolated(unsafe) let output = attenuationBuffer
                    nonisolated(unsafe) let grid = materialBuffer
                    nonisolated(unsafe) let emitterGrid = emitterBuffer
                    DispatchQueue.concurrentPerform(iterations: bandCount) { band in
                        for y in (band * bandRows)..<min(height, (band + 1) * bandRows) {
                            let worldY = cameraY + height / 2 - 1 - y
                            // Residency of the chunk the row last looked up: one set
                            // lookup per run of cells in the same chunk.
                            var cachedChunk: ChunkPosition?
                            var cachedChunkIsResident = false
                            for x in 0..<width {
                                let worldX = cameraX + x - width / 2
                                let cell = CellPosition(x: worldX, y: worldY)
                                guard Simulation.coordinateBounds.contains(worldX),
                                      Simulation.coordinateBounds.contains(worldY),
                                      let material = try? snapshot.material(at: cell) else {
                                    continue
                                }
                                output[y * width + x] = texels[Int(material.rawValue)]
                                if let residentChunks {
                                    let chunk = ChunkPosition(cell: cell)
                                    if chunk != cachedChunk {
                                        cachedChunk = chunk
                                        cachedChunkIsResident = residentChunks.contains(chunk)
                                    }
                                    guard cachedChunkIsResident else { continue }
                                }
                                grid[y * width + x] = material.rawValue
                                // Pitch, oil, coal, and wood emit depending on their
                                // thermal state, so only they read it.
                                let isBurning = (material == .pitch || material == .oil || material == .coal || material == .wood)
                                    && (try? snapshot.thermalState(at: cell))?.isBurning == true
                                emitterGrid[y * width + x] =
                                    FixturePixels.emissiveLight(material: material, isBurning: isBurning) != nil
                            }
                        }
                    }
                }
            }
        }

        // The 3x3 neighbourhood crosses band edges, so the surface pass starts
        // once the whole material grid is written.
        let isReflective = MaterialOptics.isReflective
        let isClear = MaterialOptics.isClear
        let floorFlags = Float(LightGlintMask.selfLightFloorFlag)
        let surfaceFlags = Float(LightGlintMask.surfaceFlag)
        materials.withUnsafeBufferPointer { materialBuffer in
            emitters.withUnsafeBufferPointer { emitterBuffer in
                glint.withUnsafeMutableBufferPointer { glintBuffer in
                    nonisolated(unsafe) let grid = materialBuffer
                    nonisolated(unsafe) let emitterGrid = emitterBuffer
                    nonisolated(unsafe) let output = glintBuffer
                    DispatchQueue.concurrentPerform(iterations: bandCount) { band in
                        for y in (band * bandRows)..<min(height, (band + 1) * bandRows) {
                            for x in 0..<width {
                                // The floor flag holds on every emitting texel,
                                // border and non-reflective cells included.
                                let flags: Float = emitterGrid[y * width + x] ? floorFlags : 0
                                if flags != 0 {
                                    output[y * width + x] = LightGlintMask.Texel(0, 0, 0, flags)
                                }
                                let centre = grid[y * width + x]
                                guard centre != unknownCell, isReflective[Int(centre)],
                                      x > 0, y > 0, x < width - 1, y < height - 1 else { continue }
                                var normalX = 0
                                var normalY = 0
                                var hasUnknownNeighbour = false
                                var hasClearEdgeNeighbour = false
                                for deltaY in -1...1 {
                                    for deltaX in -1...1 where deltaX != 0 || deltaY != 0 {
                                        let neighbour = grid[(y + deltaY) * width + x + deltaX]
                                        if neighbour == unknownCell {
                                            hasUnknownNeighbour = true
                                        } else if isClear[Int(neighbour)] {
                                            let isEdge = deltaX == 0 || deltaY == 0
                                            let weight = isEdge ? 2 : 1
                                            normalX += weight * deltaX
                                            normalY += weight * deltaY
                                            hasClearEdgeNeighbour = hasClearEdgeNeighbour || isEdge
                                        }
                                    }
                                }
                                guard !hasUnknownNeighbour, hasClearEdgeNeighbour,
                                      normalX != 0 || normalY != 0 else { continue }
                                output[y * width + x] = LightGlintMask.Texel(
                                    Float(normalX),
                                    Float(normalY),
                                    Float(centre),
                                    surfaceFlags + flags
                                )
                            }
                        }
                    }
                }
            }
        }
        return (attenuation, glint)
    }

    /// Validates, projects, and clamps light sources into the packed records
    /// consumed by the CPU light map and the Metal kernel. Dropped: ambient
    /// lights, non-finite or non-positive radius or intensity, non-finite
    /// colour, and non-finite or negative `shadowSoftness` (-0.0 is accepted as
    /// a hard shadow). The radius is clamped to the viewport diagonal and the
    /// softness to that radius, which bounds every shadow ray.
    public static func packedLights(
        from sources: [RenderLightSource],
        camera: RenderCamera,
        width: Int,
        height: Int
    ) -> [GPULight] {
        let diagonal = hypot(Float(width), Float(height))
        let cameraX = Double(camera.position.x.rounded())
        let cameraY = Double(camera.position.y.rounded())
        return sources.compactMap { source in
            guard !source.type.isAmbient,
                  source.radius.isFinite, source.radius > 0,
                  source.intensity.isFinite, source.intensity > 0,
                  source.color.x.isFinite, source.color.y.isFinite, source.color.z.isFinite,
                  source.shadowSoftness.isFinite, source.shadowSoftness >= 0 else { return nil }
            let x = Int(Double(source.position.x) - cameraX) + width / 2
            let y = height / 2 - 1 - Int(Double(source.position.y) - cameraY)
            let radius = min(source.radius, diagonal)
            return GPULight(
                positionRadius: SIMD4<Float>(Float(x), Float(y), radius, source.castsOcclusion ? 1 : 0),
                colorIntensity: SIMD4<Float>(source.color.x, source.color.y, source.color.z, source.intensity),
                shadowSoftness: min(source.shadowSoftness, radius)
            )
        }
    }

    /// CPU light map for render-frame light sources over the snapshot's
    /// attenuation and glint masks (`lightMasks`). Each texel holds the
    /// accumulated light colour (RGB, rounded to the nearest byte) with alpha
    /// 255 when any channel is lit.
    public static func lightMap(
        lightSources: [RenderLightSource],
        snapshot: SimulationSnapshot?,
        viewport: FixtureViewport,
        camera: RenderCamera? = nil,
        residentChunks: Set<ChunkPosition>? = nil
    ) -> [UInt8] {
        let width = viewport.columns
        let height = viewport.rows
        let projection = projectionCamera(for: camera, viewport: viewport)
        let masks = snapshot.map {
            lightMasks(snapshot: $0, viewport: viewport, camera: camera, residentChunks: residentChunks)
        } ?? (
            attenuation: [LightAttenuationMask.Texel](repeating: .zero, count: width * height),
            glint: LightGlintMask.empty(width: width, height: height)
        )
        return lightMap(
            packedLights: packedLights(from: lightSources, camera: projection, width: width, height: height),
            attenuationMask: masks.attenuation,
            glintMask: masks.glint,
            width: width,
            height: height
        )
    }

    /// CPU light map for packed lights; the same computation as the Metal
    /// `lightingCompute` kernel, over the same `LightTileLists`. Tiles are
    /// processed in parallel and each walks only its own light list; within a
    /// texel, lights accumulate in buffer order, so the result is identical to
    /// a serial pass over every light. `glintMask` holds exactly
    /// `width * height` texels; pass `LightGlintMask.empty` for no glint and
    /// no self-light floor, since the mask carries both flags.
    public static func lightMap(
        packedLights lights: [GPULight],
        attenuationMask: [LightAttenuationMask.Texel],
        glintMask: [LightGlintMask.Texel],
        width: Int,
        height: Int
    ) -> [UInt8] {
        precondition(width >= 0 && height >= 0)
        precondition(glintMask.count == width * height, "the glint mask covers another grid")
        return lightMap(
            packedLights: lights,
            tileLists: LightTileLists(lights: lights, width: width, height: height),
            attenuationMask: attenuationMask,
            glintMask: glintMask,
            width: width,
            height: height
        )
    }

    /// CPU light map over prebuilt tile lists; tests and the benchmark pass
    /// `LightTileLists.everyLightInEveryTile` here to compare against no culling;
    /// tests pass `glintStrength: 0` to compare against no glint and
    /// `selfLightFloor: 0` to compare against no self-light floor.
    static func lightMap(
        packedLights lights: [GPULight],
        tileLists: LightTileLists,
        attenuationMask: [LightAttenuationMask.Texel],
        glintMask: [LightGlintMask.Texel],
        width: Int,
        height: Int,
        glintStrength: Float = LightingPass.glintStrength,
        selfLightFloor: Float = LightingPass.selfLightFloor
    ) -> [UInt8] {
        precondition(width >= 0 && height >= 0)
        precondition(attenuationMask.count >= width * height)
        precondition(glintMask.count >= width * height)
        precondition(tileLists.width == width && tileLists.height == height, "tile lists cover another grid")
        precondition(tileLists.lightCount == lights.count, "tile lists index another light array")
        let pixelCount = width * height
        var accumulated = [SIMD3<Float>](repeating: .zero, count: pixelCount)
        let tileColumns = tileLists.tileColumns
        // Every buffer the tiles read is borrowed once here, so the hot loop
        // touches no shared reference counts. The tiles only read the inputs and
        // write disjoint texels, and every borrow outlives `concurrentPerform`.
        lights.withUnsafeBufferPointer { lightPointer in
            attenuationMask.withUnsafeBufferPointer { maskPointer in
                glintMask.withUnsafeBufferPointer { glintPointer in
                    MaterialOptics.glintOptics.withUnsafeBufferPointer { opticsPointer in
                        shadowDiscOffsets.withUnsafeBufferPointer { discPointer in
                            tileLists.offsets.withUnsafeBufferPointer { offsetPointer in
                                tileLists.lightIndices.withUnsafeBufferPointer { indexPointer in
                                    accumulated.withUnsafeMutableBufferPointer { accumulatedBuffer in
                                        nonisolated(unsafe) let lightBuffer = lightPointer
                                        nonisolated(unsafe) let maskBuffer = maskPointer
                                        nonisolated(unsafe) let glintBuffer = glintPointer
                                        nonisolated(unsafe) let opticsBuffer = opticsPointer
                                        nonisolated(unsafe) let discBuffer = discPointer
                                        nonisolated(unsafe) let offsetBuffer = offsetPointer
                                        nonisolated(unsafe) let indexBuffer = indexPointer
                                        nonisolated(unsafe) let output = accumulatedBuffer
                                        DispatchQueue.concurrentPerform(iterations: tileLists.tileCount) { tile in
                                            accumulateTile(
                                                tile,
                                                tileColumns: tileColumns,
                                                offsets: offsetBuffer,
                                                lightIndices: indexBuffer,
                                                lights: lightBuffer,
                                                mask: maskBuffer,
                                                glint: glintBuffer,
                                                glintOptics: opticsBuffer,
                                                glintStrength: glintStrength,
                                                disc: discBuffer,
                                                width: width,
                                                height: height,
                                                into: output
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        var bytes = [UInt8](repeating: 0, count: pixelCount * 4)
        let floorFlag = LightGlintMask.selfLightFloorFlag
        for index in 0..<pixelCount {
            var color = accumulated[index]
            if LightGlintMask.flags(glintMask[index]) & floorFlag != 0 {
                color = SIMD3(
                    max(min(max(color.x, 0), 1), selfLightFloor),
                    max(min(max(color.y, 0), 1), selfLightFloor),
                    max(min(max(color.z, 0), 1), selfLightFloor)
                )
            }
            let offset = index * 4
            bytes[offset] = byte(color.x)
            bytes[offset + 1] = byte(color.y)
            bytes[offset + 2] = byte(color.z)
            bytes[offset + 3] = color.x > 0 || color.y > 0 || color.z > 0 ? 255 : 0
        }
        return bytes
    }

    /// `1 / (1 + D^2)`, or 0 once `D` reaches `maxEffectiveDepth`.
    public static func transmission(effectiveDepth: Float) -> Float {
        guard effectiveDepth < maxEffectiveDepth else { return 0 }
        return 1 / (1 + effectiveDepth * effectiveDepth)
    }

    /// Full intensity through `radius`, then a smoothstep fade to zero at twice
    /// the radius: `1 - smoothstep(n)` with `n = (d - r) / r`, evaluated as
    /// `smoothstep(m)` with `m = 1 - n = (2r - d) / r`. The two are equal; the
    /// second form does not cancel to exactly 0 just inside the outer edge, so
    /// the CPU and Metal paths agree on which texels are lit.
    public static func pointLightFalloff(distanceSquared: Float, radius: Float) -> Float {
        guard distanceSquared > radius * radius else { return 1 }
        let remaining = (radius * 2 - distanceSquared.squareRoot()) / radius
        return remaining * remaining * (3 - 2 * remaining)
    }

    /// RGB transmission of one ray from `origin` (texel space) to the centre of
    /// the target texel. The light's own cell never attenuates; every other cell
    /// in the grid adds `pathLength * texel` to the accumulated depth and
    /// absorption, the target cell up to its centre.
    @inline(__always)
    public static func rayTransmission(
        origin: SIMD2<Float>,
        targetX: Int,
        targetY: Int,
        lightCellX: Int,
        lightCellY: Int,
        attenuationMask: [LightAttenuationMask.Texel],
        width: Int,
        height: Int
    ) -> SIMD3<Float> {
        precondition(attenuationMask.count >= width * height)
        return attenuationMask.withUnsafeBufferPointer { mask in
            rayTransmission(
                originX: origin.x,
                originY: origin.y,
                targetX: targetX,
                targetY: targetY,
                lightCellX: lightCellX,
                lightCellY: lightCellY,
                mask: mask,
                width: width,
                height: height
            )
        }
    }

    /// Soft-shadow RGB transmission of a packed light at a texel: one centre ray
    /// for `shadowSoftness <= 0`, otherwise the per-channel mean over
    /// `shadowSampleCount` disc origins.
    @inline(__always)
    public static func shadowTransmission(
        light: GPULight,
        targetX: Int,
        targetY: Int,
        attenuationMask: [LightAttenuationMask.Texel],
        width: Int,
        height: Int
    ) -> SIMD3<Float> {
        precondition(attenuationMask.count >= width * height)
        return attenuationMask.withUnsafeBufferPointer { mask in
            shadowDiscOffsets.withUnsafeBufferPointer { disc in
                shadowTransmission(
                    light: light, targetX: targetX, targetY: targetY,
                    mask: mask, disc: disc, width: width, height: height
                )
            }
        }
    }

    // MARK: - Hot loop

    /// Accumulates one tile's listed lights over the part of each light's
    /// `texelBounds` inside the tile: the arriving light, plus its glint on
    /// the surface texels of `glint`.
    private static func accumulateTile(
        _ tile: Int,
        tileColumns: Int,
        offsets: UnsafeBufferPointer<UInt32>,
        lightIndices: UnsafeBufferPointer<UInt32>,
        lights: UnsafeBufferPointer<GPULight>,
        mask: UnsafeBufferPointer<LightAttenuationMask.Texel>,
        glint: UnsafeBufferPointer<LightGlintMask.Texel>,
        glintOptics: UnsafeBufferPointer<SIMD4<Float>>,
        glintStrength: Float,
        disc: UnsafeBufferPointer<SIMD2<Float>>,
        width: Int,
        height: Int,
        into accumulated: UnsafeMutableBufferPointer<SIMD3<Float>>
    ) {
        let tileSize = LightTileLists.tileSize
        let tileMinX = (tile % tileColumns) * tileSize
        let tileMinY = (tile / tileColumns) * tileSize
        let tileMaxX = min(width, tileMinX + tileSize) - 1
        let tileMaxY = min(height, tileMinY + tileSize) - 1
        for entry in Int(offsets[tile])..<Int(offsets[tile + 1]) {
            let light = lights[Int(lightIndices[entry])]
            guard let bounds = LightTileLists.texelBounds(of: light, width: width, height: height) else { continue }
            let minX = max(tileMinX, bounds.minX)
            let maxX = min(tileMaxX, bounds.maxX)
            let minY = max(tileMinY, bounds.minY)
            let maxY = min(tileMaxY, bounds.maxY)
            guard minX <= maxX, minY <= maxY else { continue }
            let lightX = light.positionRadius.x
            let lightY = light.positionRadius.y
            let radius = light.positionRadius.z
            let outerRadius = radius * 2
            let color = SIMD3<Float>(light.colorIntensity.x, light.colorIntensity.y, light.colorIntensity.z)
            let intensity = light.colorIntensity.w
            let castsOcclusion = light.positionRadius.w > 0.5
            for y in minY...maxY {
                for x in minX...maxX {
                    let deltaX = Float(x) - lightX
                    let deltaY = Float(y) - lightY
                    let distanceSquared = deltaX * deltaX + deltaY * deltaY
                    guard distanceSquared < outerRadius * outerRadius else { continue }
                    var transmission = SIMD3<Float>(repeating: 1)
                    if castsOcclusion {
                        transmission = shadowTransmission(
                            light: light, targetX: x, targetY: y,
                            mask: mask, disc: disc, width: width, height: height
                        )
                        guard transmission.max() > 0 else { continue }
                    }
                    let falloff = pointLightFalloff(distanceSquared: distanceSquared, radius: radius)
                    // Per channel the same products, in the same order, as
                    // `color * (intensity * falloff * transmission)` with a
                    // scalar transmission.
                    let arriving = color * ((intensity * falloff) * transmission)
                    accumulated[y * width + x] += arriving
                    let surface = glint[y * width + x]
                    guard LightGlintMask.flags(surface) & LightGlintMask.surfaceFlag != 0,
                          distanceSquared > 0 else { continue }
                    // Fresnel reflection of the arriving light; the raw normal
                    // is normalised here, the vector to the light by its length.
                    let toLightX = -deltaX
                    let toLightY = -deltaY
                    let normalLength = (surface.x * surface.x + surface.y * surface.y).squareRoot()
                    let cosTheta = (surface.x * toLightX + surface.y * toLightY)
                        / (normalLength * distanceSquared.squareRoot())
                    guard cosTheta > 0 else { continue }
                    let optics = glintOptics[Int(surface.z)]
                    let reflectance = glintReflectance(cosTheta: cosTheta, r0: optics.x)
                    let tint = SIMD3<Float>(optics.y, optics.z, optics.w)
                    accumulated[y * width + x] += arriving * ((glintStrength * reflectance) * tint)
                }
            }
        }
    }

    /// Schlick reflectance `r0 + (1 - r0) * (1 - cosTheta)^5`, written out as
    /// products in the order the Metal `noirpxGlintReflectance` uses.
    @inline(__always)
    static func glintReflectance(cosTheta: Float, r0: Float) -> Float {
        let complement = 1 - cosTheta
        let complementSquared = complement * complement
        let complementFifth = complementSquared * complementSquared * complement
        return r0 + (1 - r0) * complementFifth
    }

    @inline(__always)
    private static func shadowTransmission(
        light: GPULight,
        targetX: Int,
        targetY: Int,
        mask: UnsafeBufferPointer<LightAttenuationMask.Texel>,
        disc: UnsafeBufferPointer<SIMD2<Float>>,
        width: Int,
        height: Int
    ) -> SIMD3<Float> {
        let lightCellX = Int(light.positionRadius.x)
        let lightCellY = Int(light.positionRadius.y)
        let centreX = light.positionRadius.x + 0.5
        let centreY = light.positionRadius.y + 0.5
        let softness = light.shadowSoftness
        guard softness > 0 else {
            return rayTransmission(
                originX: centreX, originY: centreY,
                targetX: targetX, targetY: targetY,
                lightCellX: lightCellX, lightCellY: lightCellY,
                mask: mask, width: width, height: height
            )
        }
        var transmissionSum = SIMD3<Float>.zero
        for offset in disc {
            transmissionSum += rayTransmission(
                originX: centreX + offset.x * softness,
                originY: centreY + offset.y * softness,
                targetX: targetX, targetY: targetY,
                lightCellX: lightCellX, lightCellY: lightCellY,
                mask: mask, width: width, height: height
            )
        }
        return transmissionSum / Float(shadowSampleCount)
    }

    /// Grid walk (Amanatides-Woo) mirrored by `noirpxRayWalk` in
    /// `LightingShaderSource.metal`; keep the operation order identical.
    @inline(__always)
    private static func rayTransmission(
        originX: Float,
        originY: Float,
        targetX: Int,
        targetY: Int,
        lightCellX: Int,
        lightCellY: Int,
        mask: UnsafeBufferPointer<LightAttenuationMask.Texel>,
        width: Int,
        height: Int
    ) -> SIMD3<Float> {
        let endX = Float(targetX) + 0.5
        let endY = Float(targetY) + 0.5
        let deltaX = endX - originX
        let deltaY = endY - originY
        let rayLength = (deltaX * deltaX + deltaY * deltaY).squareRoot()
        var cellX = Int(originX.rounded(.down))
        var cellY = Int(originY.rounded(.down))
        let stepX = deltaX > 0 ? 1 : (deltaX < 0 ? -1 : 0)
        let stepY = deltaY > 0 ? 1 : (deltaY < 0 ? -1 : 0)
        let tDeltaX = stepX != 0 ? rayLength / abs(deltaX) : rayInfinity
        let tDeltaY = stepY != 0 ? rayLength / abs(deltaY) : rayInfinity
        var tMaxX = stepX > 0 ? (Float(cellX) + 1 - originX) * tDeltaX
            : (stepX < 0 ? (originX - Float(cellX)) * tDeltaX : rayInfinity)
        var tMaxY = stepY > 0 ? (Float(cellY) + 1 - originY) * tDeltaY
            : (stepY < 0 ? (originY - Float(cellY)) * tDeltaY : rayInfinity)
        let maxSteps = abs(targetX - cellX) + abs(targetY - cellY) + 2
        let depthLimit = maxEffectiveDepth
        var travelled: Float = 0
        // x: effective depth D; y, z, w: optical depth tau for R, G, B.
        var optical = LightAttenuationMask.Texel.zero
        for _ in 0...maxSteps {
            let tExit = min(min(tMaxX, tMaxY), rayLength)
            let isLightCell = cellX == lightCellX && cellY == lightCellY
            if !isLightCell, cellX >= 0, cellY >= 0, cellX < width, cellY < height {
                optical += (tExit - travelled) * mask[cellY * width + cellX]
                if optical.x >= depthLimit { return .zero }
            }
            if tExit >= rayLength { break }
            // Step into the next cell along the nearer boundary, or along both
            // at an exact corner; here tExit == min(tMaxX, tMaxY). Selects, not
            // branches: the order of x and y crossings is unpredictable.
            let moveX = tMaxX <= tMaxY
            let moveY = tMaxY <= tMaxX
            travelled = tExit
            cellX += moveX ? stepX : 0
            cellY += moveY ? stepY : 0
            tMaxX += moveX ? tDeltaX : 0
            tMaxY += moveY ? tDeltaY : 0
        }
        let depthTransmission = transmission(effectiveDepth: optical.x)
        // An untinted ray returns the depth transmission itself, not a product
        // with exp(0).
        if optical.y == 0, optical.z == 0, optical.w == 0 {
            return SIMD3(repeating: depthTransmission)
        }
        return SIMD3(
            depthTransmission * exp(-optical.y),
            depthTransmission * exp(-optical.z),
            depthTransmission * exp(-optical.w)
        )
    }

    private static func byte(_ value: Float) -> UInt8 {
        UInt8((min(1, max(0, value)) * 255).rounded(.toNearestOrEven))
    }

    // MARK: - Fixture sources

    /// Builds the legacy fixture source list from the immutable snapshot, in
    /// the same id order as `RenderFrameBuilder` (player id 0 first). `witch` nil
    /// is the idle witch drawn at the character's position; without a character
    /// there is neither a player light nor a wand light.
    static func fixtureLightSources(
        snapshot: SimulationSnapshot,
        viewport: FixtureViewport,
        character: FixtureCharacter?,
        witch: RenderWitch? = nil
    ) -> [RenderLightSource] {
        var sources: [RenderLightSource] = []
        var id: UInt64 = 1000
        for chunk in snapshot.fullChunks where viewport.visibleChunks.contains(chunk.position) {
            for (index, material) in chunk.cells.enumerated() where material != .empty {
                let isFlammableBurning = (material == .pitch || material == .oil || material == .coal || material == .wood) && chunk.thermalStates[index].isBurning
                let burning = isFlammableBurning
                guard let emission = FixturePixels.emissiveLight(material: material, isBurning: burning) else {
                    continue
                }
                let x = chunk.position.x * Simulation.chunkWidth + index % Simulation.chunkWidth
                let y = chunk.position.y * Simulation.chunkWidth + index / Simulation.chunkWidth
                sources.append(RenderLightSource(
                    id: id,
                    type: RenderLightSource.LightType.emissiveMaterialType(material) ?? .point,
                    position: CellPosition(x: x, y: y),
                    color: SIMD3<Float>(emission.r, emission.g, emission.b),
                    radius: emission.radius,
                    castsOcclusion: true,
                    intensity: emission.intensity,
                    shadowSoftness: RenderLightSource.defaultShadowSoftness
                ))
                id += 1
            }
        }
        if let character {
            sources.append(RenderLightSource(
                id: 0,
                type: .point,
                position: character.cameraCenter,
                color: SIMD3<Float>(repeating: 1),
                radius: 110,
                castsOcclusion: true,
                intensity: 0.6,
                shadowSoftness: RenderLightSource.defaultShadowSoftness
            ))
            if let wandLight = RenderLightSource.wandLight(of: witch ?? .idle(at: character.position)) {
                sources.append(wandLight)
            }
        }
        return sources.sorted { $0.id < $1.id }
    }
}
