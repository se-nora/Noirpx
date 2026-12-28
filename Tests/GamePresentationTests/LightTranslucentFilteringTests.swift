import CryptoKit
#if canImport(Metal)
import Metal
#endif
import XCTest
@testable import GamePresentation
import SimulationCore

final class LightTranslucentFilteringTests: XCTestCase {
    /// A scene holding only untinted materials (rock, sand, gold), lit by white
    /// and coloured lights with soft, hard, and no shadows: its CPU light map
    /// keeps the bytes that depth falloff alone produces (recorded at commit
    /// 6b64d6fd).
    func testUntintedSceneMatchesBaseDigest() throws {
        let snapshot = try LightingFixtureScene.snapshot(Self.untintedSceneCells())
        let viewport = try XCTUnwrap(FixtureViewport(
            drawableWidth: 1280,
            drawableHeight: 720,
            center: CellPosition(x: 0, y: 0),
            longEdgeCells: 128
        ))
        func light(
            _ id: UInt64,
            _ x: Int,
            _ y: Int,
            color: SIMD3<Float>,
            radius: Float,
            intensity: Float,
            softness: Float,
            occludes: Bool = true
        ) -> RenderLightSource {
            RenderLightSource(
                id: id,
                type: .point,
                position: CellPosition(x: x, y: y),
                color: color,
                radius: radius,
                castsOcclusion: occludes,
                intensity: intensity,
                shadowSoftness: softness
            )
        }
        let lights = [
            light(1, -40, 0, color: SIMD3(1, 1, 1), radius: 40, intensity: 0.8, softness: 2),
            light(2, 0, 0, color: SIMD3(1, 0.1, 0.1), radius: 30, intensity: 0.7, softness: 0),
            light(3, 10, 25, color: SIMD3(0.2, 0.4, 1), radius: 25, intensity: 0.9, softness: 3.5),
            light(4, 12, -22, color: SIMD3(0.3, 1, 0.6), radius: 15, intensity: 0.6, softness: 1.5),
            light(5, 30, 20, color: SIMD3(0.9, 0.9, 0.2), radius: 12, intensity: 0.5, softness: 2, occludes: false)
        ]

        let map = LightingPass.lightMap(lightSources: lights, snapshot: snapshot, viewport: viewport)

        let digest = SHA256.hash(data: map).map { String(format: "%02x", $0) }.joined()
        print("LIGHT_TINT_UNTINTED digest=\(digest)")
        XCTAssertEqual(digest, "fa2981dccb4997aebb3a5f2a680414a3afce9b3f04d788bcd27eb1e217947a28")
    }

    /// The digest above proves "untinted scenes keep their bytes" only while
    /// the scene holds no tinting material.
    func testUntintedFixtureHasNoTintedMaterial() {
        for (position, material) in Self.untintedSceneCells() {
            XCTAssertEqual(MaterialOptics.of(material).transmission, .one, "\(material) at \(position)")
        }
    }

    // MARK: - Single rays

    /// One water cell between light and target dims every channel by depth
    /// and filters at most 2 % of any channel; the light's own cell does not
    /// count.
    func testOneWaterCellFiltersUnderTwoPercent() {
        let water = MaterialOptics.of(.water).maskTexel
        var mask = [LightAttenuationMask.Texel](repeating: .zero, count: 6)
        mask[1] = water
        mask[2] = water
        let ray = waterRay(mask: mask, targetX: 3)
        let depthOnly = LightingPass.transmission(effectiveDepth: 1.0 / 8)
        for lane in 0..<3 {
            XCTAssertGreaterThanOrEqual(ray[lane] / depthOnly, 0.98, "lane \(lane)")
            XCTAssertLessThanOrEqual(ray[lane], depthOnly, "lane \(lane)")
        }
        // Water absorbs no blue, so blue carries exactly the depth term of D = 1/8.
        XCTAssertEqual(ray.z, depthOnly)
    }

    /// Fifteen water cells leave blue at the depth falloff alone and shift
    /// the hue: red and green keep 0.981^15 and 0.989^15 of it.
    func testFifteenWaterCellsShiftHueTowardBlue() {
        let water = MaterialOptics.of(.water).maskTexel
        var mask = [LightAttenuationMask.Texel](repeating: .zero, count: 20)
        for x in 2...16 {
            mask[x] = water
        }
        let ray = waterRay(mask: mask, targetX: 17)
        XCTAssertEqual(ray.x / ray.z, 0.75, accuracy: 0.03)
        XCTAssertEqual(ray.y / ray.z, 0.85, accuracy: 0.03)
        XCTAssertEqual(ray.z, 1 / (1 + (15.0 / 8) * (15.0 / 8)), accuracy: 1e-4)
    }

    /// A white light seen through four lava cells turns orange, through four
    /// water cells blue.
    func testLavaLightTurnsOrangeAndWaterLightTurnsBlue() {
        let width = 12
        let light = GPULight(
            positionRadius: SIMD4<Float>(1, 0, 20, 1),
            colorIntensity: SIMD4<Float>(1, 1, 1, 0.5),
            shadowSoftness: 0
        )
        func filtered(through material: Material) -> (red: UInt8, green: UInt8, blue: UInt8) {
            var mask = [LightAttenuationMask.Texel](repeating: .zero, count: width)
            for x in 3...6 {
                mask[x] = MaterialOptics.of(material).maskTexel
            }
            let map = LightingPass.lightMap(
                packedLights: [light], attenuationMask: mask, glintMask: LightGlintMask.empty(width: width, height: 1),
                width: width, height: 1
            )
            let offset = 8 * 4
            return (map[offset], map[offset + 1], map[offset + 2])
        }
        let lava = filtered(through: .lava)
        XCTAssertGreaterThan(lava.red, lava.green)
        XCTAssertGreaterThan(lava.green, lava.blue)
        let water = filtered(through: .water)
        XCTAssertGreaterThan(water.blue, water.green)
        XCTAssertGreaterThan(water.green, water.red)
    }

    // MARK: - Material table

    func testOpticsTableCoversEveryMaterial() {
        let expected: [Material: (depth: Float?, transmission: SIMD3<Float>)] = [
            .empty: (nil, SIMD3(1, 1, 1)),
            .solid: (1, SIMD3(1, 1, 1)),
            .sand: (1.5, SIMD3(1, 1, 1)),
            .water: (8, SIMD3(0.981, 0.989, 1.000)),
            .fire: (nil, SIMD3(1, 1, 1)),
            .pitch: (1, SIMD3(1, 1, 1)),
            .oil: (4, SIMD3(1.000, 0.990, 0.980)),
            .steam: (nil, SIMD3(0.990, 0.990, 1.000)),
            .lava: (4, SIMD3(1.000, 0.850, 0.750)),
            .acid: (6, SIMD3(0.980, 1.000, 0.980)),
            .blood: (4, SIMD3(1.000, 0.900, 0.900)),
            .slime: (5, SIMD3(0.982, 1.000, 0.982)),
            .ice: (3, SIMD3(0.990, 0.996, 1.000)),
            .gunpowder: (1.5, SIMD3(1, 1, 1)),
            .gold: (1, SIMD3(1, 1, 1)),
            .magicLiquid: (6, SIMD3(1.000, 0.980, 1.000)),
            .sanctuaryWall: (1, SIMD3(1, 1, 1)),
            .crystal: (3, SIMD3(1.000, 0.980, 0.995)),
            .corpse: (1.5, SIMD3(1, 1, 1)),
            .bone: (1.5, SIMD3(1, 1, 1)),
            .ash: (2, SIMD3(1, 1, 1)),
            .topsoil: (1.5, SIMD3(1, 1, 1)),
            .sandstone: (1, SIMD3(1, 1, 1)),
            .denseRock: (1, SIMD3(1, 1, 1)),
            .volcanicRock: (1, SIMD3(1, 1, 1)),
            .permafrost: (3, SIMD3(0.990, 0.996, 1.000)),
            .coal: (1.5, SIMD3(1, 1, 1)),
            .wood: (1.5, SIMD3(1, 1, 1)),
            .metal: (1, SIMD3(1, 1, 1)),
            .glass: (4, SIMD3(0.980, 0.990, 1.000))
        ]
        XCTAssertEqual(Set(expected.keys), Set(Material.allCases))
        let untinted: Set<Material> = [.empty, .fire, .solid, .sand, .pitch, .gunpowder, .gold, .sanctuaryWall,
                                       .corpse, .bone, .ash, .topsoil, .sandstone, .denseRock, .volcanicRock,
                                       .coal, .wood, .metal]
        let strongTints: Set<Material> = [.blood, .lava]

        for material in Material.allCases {
            let optics = MaterialOptics.of(material)
            guard let entry = expected[material] else {
                XCTFail("\(material) has no expected optics")
                continue
            }
            XCTAssertEqual(optics.penetrationDepth, entry.depth, "\(material) depth")
            XCTAssertEqual(optics.transmission, entry.transmission, "\(material) transmission")
            let transmission = optics.transmission
            XCTAssertGreaterThan(transmission.min(), 0, "\(material)")
            XCTAssertEqual(transmission.max(), 1, "\(material): tint is hue only")
            if untinted.contains(material) {
                XCTAssertEqual(transmission, .one, "\(material) is untinted")
            }
            if !strongTints.contains(material) {
                XCTAssertGreaterThanOrEqual(transmission.min(), 0.98, "\(material) tints gently")
            }
            let absorption = optics.absorption
            for lane in 0..<3 {
                if transmission[lane] == 1 {
                    XCTAssertEqual(absorption[lane].bitPattern, Float(0).bitPattern, "\(material) lane \(lane) is +0")
                } else {
                    XCTAssertEqual(exp(-absorption[lane]), transmission[lane], accuracy: 1e-6, "\(material) lane \(lane)")
                }
            }
            XCTAssertEqual(MaterialOptics.maskTexels[Int(material.rawValue)], optics.maskTexel, "\(material) texel")
            XCTAssertEqual(optics.maskTexel.x, optics.penetrationDepth.map { 1 / $0 } ?? 0, "\(material) texel depth")
        }
        let steam = MaterialOptics.of(.steam).maskTexel
        XCTAssertEqual(steam.x, 0, "steam does not dim")
        XCTAssertNotEqual(SIMD3(steam.y, steam.z, steam.w), .zero, "steam tints")
    }

    // MARK: - Scene

    func testTintedSceneRepeatsByteForByte() throws {
        let scene = try TintedLightingScene()
        let first = scene.cpuLightMap()
        let second = scene.cpuLightMap()
        XCTAssertEqual(first, second)
    }

    #if canImport(Metal)
    func testTintedSceneKernelMatchesCPU() throws {
        let scene = try TintedLightingScene()
        let device = try LightingMetalHarness.device()
        let kernel = try LightingMetalHarness.Kernel(device: device)
        func run(_ lights: [GPULight]) throws -> (cpu: [UInt8], gpu: [UInt8]) {
            let cpu = LightingPass.lightMap(
                packedLights: lights, attenuationMask: scene.attenuationMask, glintMask: scene.glintMask,
                width: scene.width, height: scene.height
            )
            let gpu = try kernel.run(
                lights: lights,
                tileLists: LightTileLists(lights: lights, width: scene.width, height: scene.height),
                mask: scene.attenuationMask,
                glint: scene.glintMask,
                width: scene.width,
                height: scene.height
            ).bytes
            XCTAssertEqual(gpu.count, cpu.count)
            let maxDiff = zip(cpu, gpu).map { abs(Int($0) - Int($1)) }.max() ?? 0
            print("LIGHT_TINT_PARITY lights=\(lights.count) max_diff=\(maxDiff)")
            XCTAssertLessThanOrEqual(maxDiff, 2, "CPU and Metal light maps differ by more than 2/255")
            return (cpu, gpu)
        }

        _ = try run(scene.packedLights)

        // White light only: any channel difference comes from the tint.
        let white = try run(scene.packedLights(from: [scene.whiteSoftLight]))
        let throughWater = scene.waterTexels.filter { Int(white.cpu[$0 * 4 + 2]) > Int(white.cpu[$0 * 4]) + 2 }
        let throughLava = scene.lavaTexels.filter { Int(white.cpu[$0 * 4]) > Int(white.cpu[$0 * 4 + 2]) + 2 }
        print("LIGHT_TINT_ORDER water_blue=\(throughWater.count) lava_red=\(throughLava.count)")
        XCTAssertGreaterThanOrEqual(throughWater.count, 20)
        XCTAssertGreaterThanOrEqual(throughLava.count, 20)
        for texel in throughWater {
            XCTAssertGreaterThan(white.gpu[texel * 4 + 2], white.gpu[texel * 4], "GPU keeps blue over red at \(texel)")
        }
        for texel in throughLava {
            XCTAssertGreaterThan(white.gpu[texel * 4], white.gpu[texel * 4 + 2], "GPU keeps red over blue at \(texel)")
        }
    }

    /// One rgba16Float texel per mask texel, channels in `Texel` order (r =
    /// 1/penetrationDepth, g/b/a = RGB absorption); half bit patterns of
    /// exactly representable values: 0x3C00 = 1, 0x3800 = 0.5, 0x3400 = 0.25,
    /// 0x3000 = 0.125, 0x4000 = 2.
    func testMaskTextureKeepsChannelOrderInHalfPrecision() throws {
        let device = try LightingMetalHarness.device()
        let texels: [LightAttenuationMask.Texel] = [
            SIMD4(1, 0.5, 0.25, 0.125),
            SIMD4(2, 0, 0, 0),      // depth only
            SIMD4(0, 0.125, 0.5, 1) // tint only
        ]
        let texture = try XCTUnwrap(LightAttenuationMask.makeTexture(device: device, texels: texels, width: 3, height: 1))
        XCTAssertEqual(texture.pixelFormat, .rgba16Float)
        XCTAssertEqual(LightAttenuationMask.pixelFormat, .rgba16Float)
        XCTAssertEqual(LightAttenuationMask.bytesPerRow(width: 3), 24)
        var halves = [UInt16](repeating: 0xFFFF, count: 12)
        halves.withUnsafeMutableBytes { bytes in
            texture.getBytes(
                bytes.baseAddress!,
                bytesPerRow: LightAttenuationMask.bytesPerRow(width: 3),
                from: MTLRegionMake2D(0, 0, 3, 1),
                mipmapLevel: 0
            )
        }
        XCTAssertEqual(
            halves,
            [0x3C00, 0x3800, 0x3400, 0x3000, 0x4000, 0, 0, 0, 0, 0x3000, 0x3800, 0x3C00]
        )
        XCTAssertNil(LightAttenuationMask.makeTexture(device: device, texels: texels, width: 4, height: 1))
        XCTAssertNil(LightAttenuationMask.makeTexture(device: device, texels: texels, width: 0, height: 1))
        XCTAssertNil(LightAttenuationMask.makeTexture(device: device, texels: texels, width: 3, height: 0))
    }
    #endif

    // MARK: - Helpers

    /// Cells of the untinted digest scene: rock wall, sand mound, rock block,
    /// gold row.
    private static func untintedSceneCells() -> [(CellPosition, Material)] {
        var cells: [(CellPosition, Material)] = []
        func fill(_ material: Material, x: ClosedRange<Int>, y: ClosedRange<Int>) {
            for row in y {
                for column in x {
                    cells.append((CellPosition(x: column, y: row), material))
                }
            }
        }
        fill(.solid, x: -22...(-20), y: -20...20)
        fill(.sand, x: 5...25, y: -30...(-15))
        fill(.solid, x: 30...55, y: -30...(-10))
        fill(.gold, x: -5...5, y: 18...18)
        return cells
    }

    /// Hard ray along a one-row mask from the centre of light cell 1 to the
    /// centre of `targetX`.
    private func waterRay(mask: [LightAttenuationMask.Texel], targetX: Int) -> SIMD3<Float> {
        LightingPass.rayTransmission(
            origin: SIMD2<Float>(1.5, 0.5),
            targetX: targetX,
            targetY: 0,
            lightCellX: 1,
            lightCellY: 0,
            attenuationMask: mask,
            width: mask.count,
            height: 1
        )
    }
}

/// 128 x 72 scene with tinting materials: a water pool 13 cells deep, a lava
/// block, and a rock wall, lit by the white soft (2), red hard (0), and blue
/// soft (3.5) lights of `LightingFixtureScene`. The white light reaches the
/// pool and the lava block unobstructed.
struct TintedLightingScene {
    static let waterPool = (x: -12...12, y: -32...(-20))
    static let lavaBlock = (x: 5...15, y: -6...6)
    static let rockWall = (x: 40...42, y: -20...20)

    let snapshot: SimulationSnapshot
    let viewport: FixtureViewport
    let whiteSoftLight: RenderLightSource
    let sources: [RenderLightSource]
    let packedLights: [GPULight]
    let attenuationMask: [LightAttenuationMask.Texel]
    let glintMask: [LightGlintMask.Texel]

    var width: Int { viewport.columns }
    var height: Int { viewport.rows }

    init() throws {
        var cells: [(CellPosition, Material)] = []
        func fill(_ material: Material, _ region: (x: ClosedRange<Int>, y: ClosedRange<Int>)) {
            for y in region.y {
                for x in region.x {
                    cells.append((CellPosition(x: x, y: y), material))
                }
            }
        }
        fill(.water, Self.waterPool)
        fill(.lava, Self.lavaBlock)
        fill(.solid, Self.rockWall)
        snapshot = try LightingFixtureScene.snapshot(cells)
        viewport = try XCTUnwrap(FixtureViewport(
            drawableWidth: 1280,
            drawableHeight: 720,
            center: CellPosition(x: 0, y: 0),
            longEdgeCells: 128
        ))
        func light(
            _ id: UInt64,
            _ x: Int,
            _ y: Int,
            color: SIMD3<Float>,
            radius: Float,
            intensity: Float,
            softness: Float
        ) -> RenderLightSource {
            RenderLightSource(
                id: id,
                type: .point,
                position: CellPosition(x: x, y: y),
                color: color,
                radius: radius,
                castsOcclusion: true,
                intensity: intensity,
                shadowSoftness: softness
            )
        }
        whiteSoftLight = light(1, -40, 0, color: SIMD3(1, 1, 1), radius: 40, intensity: 0.8, softness: 2)
        sources = [
            whiteSoftLight,
            light(2, 0, 0, color: SIMD3(1, 0.1, 0.1), radius: 30, intensity: 0.7, softness: 0),
            light(3, 10, 25, color: SIMD3(0.2, 0.4, 1), radius: 25, intensity: 0.9, softness: 3.5)
        ]
        let masks = LightingPass.lightMasks(snapshot: snapshot, viewport: viewport, residentChunks: nil)
        attenuationMask = masks.attenuation
        glintMask = masks.glint
        packedLights = Self.packedLights(from: sources, viewport: viewport)
    }

    func packedLights(from sources: [RenderLightSource]) -> [GPULight] {
        Self.packedLights(from: sources, viewport: viewport)
    }

    private static func packedLights(from sources: [RenderLightSource], viewport: FixtureViewport) -> [GPULight] {
        LightingPass.packedLights(
            from: sources,
            camera: LightingPass.projectionCamera(for: nil, viewport: viewport),
            width: viewport.columns,
            height: viewport.rows
        )
    }

    /// The full CPU path: mask build, packing, and light map.
    func cpuLightMap() -> [UInt8] {
        LightingPass.lightMap(lightSources: sources, snapshot: snapshot, viewport: viewport)
    }

    /// Texels inside the water pool and below it to the viewport's bottom edge.
    var waterTexels: [Int] {
        texels(x: Self.waterPool.x, y: (viewport.center.y - height / 2)...Self.waterPool.y.upperBound)
    }

    /// Texels behind the lava block (away from the white light) up to the rock
    /// wall. The block's own texels are left out: lava emits, so the self-light
    /// floor raises them to grey.
    var lavaTexels: [Int] {
        texels(x: (Self.lavaBlock.x.upperBound + 1)...(Self.rockWall.x.lowerBound - 1), y: Self.lavaBlock.y)
    }

    /// Light-map texel indices of world cells (row 0 = top viewport row).
    private func texels(x: ClosedRange<Int>, y: ClosedRange<Int>) -> [Int] {
        y.flatMap { worldY in
            x.map { worldX in
                (height / 2 - 1 - (worldY - viewport.center.y)) * width + (worldX - viewport.center.x + width / 2)
            }
        }
    }
}
