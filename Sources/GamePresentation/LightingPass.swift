import Foundation
import SimulationCore

/// Builds the deterministic CPU light map used by the headless renderer and the
/// Metal fallback.
///
/// Lighting model, shared operation for operation with the Metal
/// `lightingCompute` kernel in `LightingShaderSource`:
/// - Each material has a presentation-only `lightPenetrationDepth`. Along a ray
///   from the light to a texel centre the effective depth is
///   `D = sum(pathLengthInCell / lightPenetrationDepth)`, including the target
///   cell and excluding the light's own cell; transmission is `1 / (1 + D^2)`
///   and drops to 0 once it would fall below `transmissionCutoff`.
/// - A light with `shadowSoftness > 0` is a disc of that radius; transmission
///   is the average over `shadowSampleCount` fixed Vogel-disc ray origins, so
///   penumbrae widen with softness and with distance from the occluder.
/// - Point lights stay at full intensity through their radius, then fade with a
///   smoothstep to zero at twice that radius, measured from the light centre.
/// - The light map holds light only; the composite multiplies the base colour
///   by `clamp(ambient + light, 0, maxBrightness)`.
public struct LightingPass: RenderPass {
    public init() {}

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

    /// Ray-walk sentinel for an axis the ray does not move along.
    static let rayInfinity: Float = 1e30

    /// Rows per parallel attenuation-mask band.
    private static let bandRows = 8

    // MARK: - Materials

    /// Presentation-only distance in cells over which a material dims light by
    /// one effective-depth unit; nil means the material does not attenuate.
    public static func lightPenetrationDepth(_ material: Material) -> Float? {
        switch material {
        case .solid: return 1            // rock: light dies a few cells past the face
        case .sanctuaryWall: return 1    // built stone, as dense as rock
        case .gold: return 1             // dense metal ore
        case .pitch: return 1            // black tar absorbs like rock
        case .sand: return 1.5           // loose grains leave small gaps
        case .gunpowder: return 1.5      // loose powder, like sand
        case .corpse: return 1.5         // packed remains, like sand
        case .bone: return 1.5           // loose gibs, like sand
        case .ash: return 2              // light flakes leave wider gaps
        case .ice: return 3              // translucent solid
        case .crystal: return 3          // translucent mineral
        case .lava: return 4             // thick glowing melt
        case .oil: return 4              // dark liquid
        case .blood: return 4            // dark liquid
        case .slime: return 5            // murky gel
        case .acid: return 6             // thin chemical liquid
        case .magicLiquid: return 6      // luminous liquid
        case .water: return 8            // clearest liquid
        case .empty: return nil          // air
        case .fire: return nil           // flame emits light; it does not block it
        case .steam: return nil          // thin vapour
        }
    }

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

    /// Per-texel attenuation `1 / lightPenetrationDepth`, or 0 for clear
    /// materials. Cells outside the simulation bounds or not loaded in the
    /// snapshot are clear; so is everything outside the viewport, which the
    /// mask does not cover.
    public static func lightAttenuationMask(
        snapshot: SimulationSnapshot,
        viewport: FixtureViewport,
        camera: RenderCamera? = nil
    ) -> [Float] {
        let width = viewport.columns
        let height = viewport.rows
        let projection = projectionCamera(for: camera, viewport: viewport)
        let cameraX = Int(projection.position.x)
        let cameraY = Int(projection.position.y)
        var attenuation = [Float](repeating: 0, count: width * height)
        let bandCount = (height + bandRows - 1) / bandRows

        // Rows are independent reads of the immutable snapshot; bands write
        // disjoint rows, so the parallel result equals a serial pass.
        attenuation.withUnsafeMutableBufferPointer { attenuationBuffer in
            nonisolated(unsafe) let output = attenuationBuffer
            DispatchQueue.concurrentPerform(iterations: bandCount) { band in
                for y in (band * bandRows)..<min(height, (band + 1) * bandRows) {
                    let worldY = cameraY + height / 2 - 1 - y
                    for x in 0..<width {
                        let worldX = cameraX + x - width / 2
                        guard Simulation.coordinateBounds.contains(worldX),
                              Simulation.coordinateBounds.contains(worldY),
                              let material = try? snapshot.material(at: CellPosition(x: worldX, y: worldY)),
                              let depth = lightPenetrationDepth(material) else {
                            continue
                        }
                        output[y * width + x] = 1 / depth
                    }
                }
            }
        }
        return attenuation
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
    /// attenuation mask. Each texel holds the accumulated light colour (RGB,
    /// rounded to the nearest byte) with alpha 255 when any channel is lit.
    public static func lightMap(
        lightSources: [RenderLightSource],
        snapshot: SimulationSnapshot?,
        viewport: FixtureViewport,
        camera: RenderCamera? = nil
    ) -> [UInt8] {
        let width = viewport.columns
        let height = viewport.rows
        let projection = projectionCamera(for: camera, viewport: viewport)
        let attenuationMask = snapshot.map {
            lightAttenuationMask(snapshot: $0, viewport: viewport, camera: camera)
        } ?? [Float](repeating: 0, count: width * height)
        return lightMap(
            packedLights: packedLights(from: lightSources, camera: projection, width: width, height: height),
            attenuationMask: attenuationMask,
            width: width,
            height: height
        )
    }

    /// CPU light map for packed lights; the same computation as the Metal
    /// `lightingCompute` kernel, over the same `LightTileLists`. Tiles are
    /// processed in parallel and each walks only its own light list; within a
    /// texel, lights accumulate in buffer order, so the result is identical to
    /// a serial pass over every light.
    public static func lightMap(
        packedLights lights: [GPULight],
        attenuationMask: [Float],
        width: Int,
        height: Int
    ) -> [UInt8] {
        precondition(width >= 0 && height >= 0)
        return lightMap(
            packedLights: lights,
            tileLists: LightTileLists(lights: lights, width: width, height: height),
            attenuationMask: attenuationMask,
            width: width,
            height: height
        )
    }

    /// CPU light map over prebuilt tile lists; tests and the benchmark pass
    /// `LightTileLists.everyLightInEveryTile` here to compare against no culling.
    static func lightMap(
        packedLights lights: [GPULight],
        tileLists: LightTileLists,
        attenuationMask: [Float],
        width: Int,
        height: Int
    ) -> [UInt8] {
        precondition(width >= 0 && height >= 0)
        precondition(attenuationMask.count >= width * height)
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
                shadowDiscOffsets.withUnsafeBufferPointer { discPointer in
                    tileLists.offsets.withUnsafeBufferPointer { offsetPointer in
                        tileLists.lightIndices.withUnsafeBufferPointer { indexPointer in
                            accumulated.withUnsafeMutableBufferPointer { accumulatedBuffer in
                                nonisolated(unsafe) let lightBuffer = lightPointer
                                nonisolated(unsafe) let maskBuffer = maskPointer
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

        var bytes = [UInt8](repeating: 0, count: pixelCount * 4)
        for index in 0..<pixelCount {
            let color = accumulated[index]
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

    /// Transmission of one ray from `origin` (texel space) to the centre of the
    /// target texel. The light's own cell never attenuates; every other cell in
    /// the grid adds `pathLength * attenuation`, the target cell up to its centre.
    @inline(__always)
    public static func rayTransmission(
        origin: SIMD2<Float>,
        targetX: Int,
        targetY: Int,
        lightCellX: Int,
        lightCellY: Int,
        attenuationMask: [Float],
        width: Int,
        height: Int
    ) -> Float {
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

    /// Soft-shadow transmission of a packed light at a texel: one centre ray for
    /// `shadowSoftness <= 0`, otherwise the mean over `shadowSampleCount` disc
    /// origins.
    @inline(__always)
    public static func shadowTransmission(
        light: GPULight,
        targetX: Int,
        targetY: Int,
        attenuationMask: [Float],
        width: Int,
        height: Int
    ) -> Float {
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
    /// `texelBounds` inside the tile.
    private static func accumulateTile(
        _ tile: Int,
        tileColumns: Int,
        offsets: UnsafeBufferPointer<UInt32>,
        lightIndices: UnsafeBufferPointer<UInt32>,
        lights: UnsafeBufferPointer<GPULight>,
        mask: UnsafeBufferPointer<Float>,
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
                    var transmission: Float = 1
                    if castsOcclusion {
                        transmission = shadowTransmission(
                            light: light, targetX: x, targetY: y,
                            mask: mask, disc: disc, width: width, height: height
                        )
                        guard transmission > 0 else { continue }
                    }
                    let falloff = pointLightFalloff(distanceSquared: distanceSquared, radius: radius)
                    accumulated[y * width + x] += color * (intensity * falloff * transmission)
                }
            }
        }
    }

    @inline(__always)
    private static func shadowTransmission(
        light: GPULight,
        targetX: Int,
        targetY: Int,
        mask: UnsafeBufferPointer<Float>,
        disc: UnsafeBufferPointer<SIMD2<Float>>,
        width: Int,
        height: Int
    ) -> Float {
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
        var transmissionSum: Float = 0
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
        mask: UnsafeBufferPointer<Float>,
        width: Int,
        height: Int
    ) -> Float {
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
        var depth: Float = 0
        for _ in 0...maxSteps {
            let tExit = min(min(tMaxX, tMaxY), rayLength)
            let isLightCell = cellX == lightCellX && cellY == lightCellY
            if !isLightCell, cellX >= 0, cellY >= 0, cellX < width, cellY < height {
                depth += (tExit - travelled) * mask[cellY * width + cellX]
                if depth >= depthLimit { return 0 }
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
        return transmission(effectiveDepth: depth)
    }

    private static func byte(_ value: Float) -> UInt8 {
        UInt8((min(1, max(0, value)) * 255).rounded(.toNearestOrEven))
    }

    // MARK: - Fixture sources

    /// Builds the legacy fixture source list from the immutable snapshot, in
    /// the same id order as `RenderFrameBuilder` (player id 0 first).
    static func fixtureLightSources(
        snapshot: SimulationSnapshot,
        viewport: FixtureViewport,
        character: FixtureCharacter?
    ) -> [RenderLightSource] {
        var sources: [RenderLightSource] = []
        var id: UInt64 = 1000
        for chunk in snapshot.fullChunks where viewport.visibleChunks.contains(chunk.position) {
            for (index, material) in chunk.cells.enumerated() where material != .empty {
                let isPitchOrOil = material == .pitch || material == .oil
                let burning = isPitchOrOil && chunk.thermalStates[index].isBurning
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
        }
        return sources.sorted { $0.id < $1.id }
    }
}
