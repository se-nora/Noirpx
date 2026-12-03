import Foundation
import SimulationCore

/// Builds the deterministic CPU light map used by the headless renderer.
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

    /// Camera convention shared by the CPU light map, opacity mask, and Metal inputs.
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

    /// Presentation-only material opacity: solid terrain blocks, liquids attenuate,
    /// and gases/empty cells are transparent.
    public static func materialOpacityMask(
        snapshot: SimulationSnapshot,
        viewport: FixtureViewport,
        camera: RenderCamera? = nil
    ) -> [Float] {
        let width = viewport.columns
        let height = viewport.rows
        let projection = projectionCamera(for: camera, viewport: viewport)
        let cameraX = Int(projection.position.x)
        let cameraY = Int(projection.position.y)
        var opacity = [Float](repeating: 0, count: width * height)

        for y in 0..<height {
            let worldY = cameraY + height / 2 - 1 - y
            for x in 0..<width {
                let worldX = cameraX + x - width / 2
                guard Simulation.coordinateBounds.contains(worldX),
                      Simulation.coordinateBounds.contains(worldY),
                      let material = try? snapshot.material(at: CellPosition(x: worldX, y: worldY)) else {
                    continue
                }
                opacity[y * width + x] = materialOpacity(material)
            }
        }
        return opacity
    }

    /// Keeps point lights at full intensity through their radius, then smoothly
    /// fades them to zero at twice that radius. Material transmission is applied
    /// along each light ray; ambient illumination remains a separate composite input.
    public static func lightMap(
        lightSources: [RenderLightSource],
        snapshot: SimulationSnapshot?,
        viewport: FixtureViewport,
        camera: RenderCamera? = nil
    ) -> [UInt8] {
        let width = viewport.columns
        let height = viewport.rows
        let projection = projectionCamera(for: camera, viewport: viewport)
        let cameraX = Double(projection.position.x)
        let cameraY = Double(projection.position.y)
        let opacityMask = snapshot.map {
            materialOpacityMask(snapshot: $0, viewport: viewport, camera: camera)
        } ?? [Float](repeating: 0, count: width * height)
        var accumulated = [SIMD3<Float>](repeating: .zero, count: width * height)

        for source in lightSources where !source.type.isAmbient {
            guard source.radius.isFinite, source.radius > 0,
                  source.intensity.isFinite, source.intensity > 0,
                  source.color.x.isFinite, source.color.y.isFinite, source.color.z.isFinite else { continue }
            let lightX = Double(Int(Double(source.position.x) - cameraX) + width / 2)
            let lightY = Double(height / 2 - 1 - Int(Double(source.position.y) - cameraY))
            let radius = min(Double(source.radius), hypot(Double(width), Double(height)))
            let outerRadius = radius * 2
            let minX = max(0, Int(floor(lightX - outerRadius)))
            let maxX = min(width - 1, Int(ceil(lightX + outerRadius)))
            let minY = max(0, Int(floor(lightY - outerRadius)))
            let maxY = min(height - 1, Int(ceil(lightY + outerRadius)))
            guard minX <= maxX, minY <= maxY else { continue }

            for y in minY...maxY {
                for x in minX...maxX {
                    let dx = Double(x) - lightX
                    let dy = Double(y) - lightY
                    let distanceSquared = dx * dx + dy * dy
                    guard distanceSquared < outerRadius * outerRadius else { continue }
                    var transmission: Float = 1
                    if source.castsOcclusion {
                        transmission = rayTransmission(
                            fromX: lightX, y: lightY,
                            toX: Double(x), y: Double(y),
                            opacity: opacityMask, width: width, height: height
                        )
                    }
                    guard transmission > 0 else { continue }
                    let falloff: Float
                    if distanceSquared <= radius * radius {
                        falloff = 1
                    } else {
                        let normalizedDistance = Float((sqrt(distanceSquared) - radius) / radius)
                        let smoothstep = normalizedDistance * normalizedDistance
                            * (3 - 2 * normalizedDistance)
                        falloff = 1 - smoothstep
                    }
                    let contribution = source.color * (source.intensity * falloff * transmission)
                    accumulated[y * width + x] += contribution
                }
            }
        }

        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for index in accumulated.indices {
            let color = accumulated[index]
            let offset = index * 4
            bytes[offset] = byte(color.x)
            bytes[offset + 1] = byte(color.y)
            bytes[offset + 2] = byte(color.z)
            bytes[offset + 3] = color == .zero ? 0 : 255
        }
        return bytes
    }

    /// Builds the legacy fixture source list from the immutable snapshot.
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
                    intensity: emission.intensity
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
                intensity: 0.6
            ))
        }
        return sources
    }

    private static func materialOpacity(_ material: Material) -> Float {
        switch material {
        case .solid, .sand, .pitch, .ice, .gunpowder, .gold, .sanctuaryWall, .crystal:
            return 1
        case .water, .oil, .lava, .acid, .blood, .slime, .magicLiquid:
            return 0.3
        case .empty, .fire, .steam:
            return 0
        }
    }

    private static func rayTransmission(
        fromX: Double,
        y fromY: Double,
        toX: Double,
        y toY: Double,
        opacity: [Float],
        width: Int,
        height: Int
    ) -> Float {
        let deltaX = toX - fromX
        let deltaY = toY - fromY
        let steps = Int(ceil(hypot(deltaX, deltaY)))
        guard steps > 1 else { return 1 }
        var transmission: Float = 1
        var previousX = Int(fromX.rounded())
        var previousY = Int(fromY.rounded())
        for step in 1..<steps {
            let fraction = Double(step) / Double(steps)
            let x = Int((fromX + deltaX * fraction).rounded())
            let y = Int((fromY + deltaY * fraction).rounded())
            guard x != previousX || y != previousY else { continue }
            previousX = x
            previousY = y
            guard (0..<width).contains(x), (0..<height).contains(y) else { continue }
            let cellOpacity = opacity[y * width + x]
            if cellOpacity >= 1 {
                return 0
            }
            transmission *= 1 - cellOpacity
            if transmission < 0.001 { return 0 }
        }
        return transmission
    }

    private static func byte(_ value: Float) -> UInt8 {
        UInt8(Int(min(1, max(0, value)) * 255))
    }
}
