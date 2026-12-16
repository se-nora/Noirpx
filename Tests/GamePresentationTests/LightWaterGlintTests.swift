#if canImport(Metal)
import Metal
#endif
import XCTest
@testable import GamePresentation
@testable import SimulationCore

/// The Fresnel glint on reflective surfaces: the Schlick optics, the glint
/// mask's surface detection, the cases where the term must vanish, the
/// strength seam, and CPU/Metal parity.
final class LightWaterGlintTests: XCTestCase {
    func testSchlickValues() {
        let r0 = MaterialOptics.of(.water).reflectanceAtNormalIncidence
        XCTAssertEqual(r0, 0.020059, accuracy: 1e-5)
        XCTAssertEqual(LightingPass.glintReflectance(cosTheta: 1, r0: r0), r0, accuracy: 1e-7)
        let cos60 = Float(cos(60 * Double.pi / 180))
        let cos80 = Float(cos(80 * Double.pi / 180))
        XCTAssertEqual(LightingPass.glintReflectance(cosTheta: cos60, r0: r0), 0.05068, accuracy: 5e-4)
        XCTAssertEqual(LightingPass.glintReflectance(cosTheta: cos80, r0: r0), 0.39766, accuracy: 5e-4)
        XCTAssertGreaterThan(
            LightingPass.glintReflectance(cosTheta: cos80, r0: r0),
            LightingPass.glintReflectance(cosTheta: 1, r0: r0)
        )
    }

    /// A free-hanging pool glints on its whole rim with outward normals; its
    /// inside, non-reflective materials next to air, and water sealed in rock
    /// do not.
    func testSurfaceDetection() throws {
        var cells: [(CellPosition, Material)] = []
        cells += Self.block(x: -12...12, y: -32...(-20), .water)
        cells += Self.block(x: 30...33, y: 0...5, .ice)
        cells += Self.block(x: 40...42, y: 0...5, .solid)
        cells += Self.block(x: 50...52, y: 0...5, .sand)
        cells += Self.block(x: -50...(-48), y: 0...5, .lava)
        cells += Self.block(x: -40...(-30), y: 10...20, .solid).filter { cell, _ in
            !((-37)...(-33)).contains(cell.x) || !(13...17).contains(cell.y)
        }
        cells += Self.block(x: -37...(-33), y: 13...17, .water)
        let scene = try GlintScene(cells)
        let glint = scene.masks.glint
        let water = Float(Material.water.rawValue)

        func assertSurface(_ x: Int, _ y: Int, normal: SIMD2<Float>, line: UInt = #line) {
            XCTAssertEqual(glint[scene.index(x, y)], SIMD4(normal.x, normal.y, water, 1), "(\(x), \(y))", line: line)
        }
        for x in -11...11 {
            assertSurface(x, -20, normal: SIMD2(0, -4))
            assertSurface(x, -32, normal: SIMD2(0, 4))
        }
        for y in -31...(-21) {
            assertSurface(-12, y, normal: SIMD2(-4, 0))
            assertSurface(12, y, normal: SIMD2(4, 0))
        }
        assertSurface(-12, -20, normal: SIMD2(-3, -3))
        assertSurface(12, -20, normal: SIMD2(3, -3))
        assertSurface(-12, -32, normal: SIMD2(-3, 3))
        assertSurface(12, -32, normal: SIMD2(3, 3))
        for y in -31...(-21) {
            for x in -11...11 {
                XCTAssertEqual(glint[scene.index(x, y)], .zero, "submerged (\(x), \(y))")
            }
        }
        let nonReflective = [
            (30...33, 0...5), (40...42, 0...5), (50...52, 0...5), (-40...(-30), 10...20)
        ]
        for (xs, ys) in nonReflective {
            for y in ys {
                for x in xs {
                    XCTAssertEqual(glint[scene.index(x, y)], .zero, "(\(x), \(y)) is not a glint surface")
                }
            }
        }
        // Lava does not reflect; it only carries the self-light floor flag.
        let floorOnly = SIMD4<Float>(0, 0, 0, Float(LightGlintMask.selfLightFloorFlag))
        for y in 0...5 {
            for x in -50...(-48) {
                XCTAssertEqual(glint[scene.index(x, y)], floorOnly, "(\(x), \(y)) is lava, not a glint surface")
            }
        }
        let surfaceCount = glint.filter { LightGlintMask.flags($0) & LightGlintMask.surfaceFlag != 0 }.count
        XCTAssertEqual(surfaceCount, 2 * 25 + 2 * 11, "only the free pool's rim glints")
    }

    /// A surface next to a chunk outside the residency mask never glints;
    /// the same chunk resident (and absent, so all air) lets it glint, and so
    /// does a world without a residency mask. Viewport border texels never
    /// glint.
    func testNoGlintNextToUnknown() throws {
        var cells: [(CellPosition, Material)] = []
        // Chunk (-1, -2) spans y -128...-65; the air at y -64 is chunk (-1, -1).
        cells += Self.block(x: -40...(-20), y: -80...(-65), .water)
        // Free surfaces on the viewport's top row and left column, in chunk (-2, -1).
        cells += Self.block(x: -90...(-80), y: -40...(-35), .water)
        cells += Self.block(x: -100...(-85), y: -50...(-45), .water)
        let scene = try GlintScene(cells, center: CellPosition(x: -30, y: -70))
        XCTAssertEqual(ChunkPosition(cell: CellPosition(x: -30, y: -65)), ChunkPosition(x: -1, y: -2))
        XCTAssertEqual(ChunkPosition(cell: CellPosition(x: -30, y: -64)), ChunkPosition(x: -1, y: -1))

        var inView = Set<ChunkPosition>()
        for row in 0..<scene.height {
            for column in 0..<scene.width {
                inView.insert(ChunkPosition(cell: scene.cell(column: column, row: row)))
            }
        }
        XCTAssertTrue(inView.contains(ChunkPosition(x: -1, y: -1)))
        let withoutAir = scene.masks(residentChunks: inView.subtracting([ChunkPosition(x: -1, y: -1)])).glint
        let resident = scene.masks(residentChunks: inView).glint
        let unmasked = scene.masks(residentChunks: nil).glint
        let water = Float(Material.water.rawValue)

        for x in -40...(-20) {
            XCTAssertEqual(withoutAir[scene.index(x, -65)], .zero, "(\(x), -65) borders an unknown chunk")
        }
        // The corners take diagonal normals.
        for x in -39...(-21) {
            XCTAssertEqual(resident[scene.index(x, -65)], SIMD4(0, -4, water, 1), "(\(x), -65) borders resident air")
        }
        XCTAssertEqual(unmasked, resident, "no residency mask reads an absent chunk as air")

        // One texel inside the border is a surface; the border itself never is.
        XCTAssertEqual(resident[scene.index(-93, -45)], SIMD4(0, -4, water, 1))
        for glint in [withoutAir, resident, unmasked] {
            for row in 0..<scene.height {
                for column in 0..<scene.width
                where row == 0 || row == scene.height - 1 || column == 0 || column == scene.width - 1 {
                    XCTAssertEqual(glint[row * scene.width + column], .zero, "border texel (\(column), \(row))")
                }
            }
        }
    }

    /// Water touching any of the four world coordinate limits does not glint
    /// there: the cell past the limit is unknown, never empty.
    func testNoGlintAtWorldCoordinateLimit() throws {
        let limit = Simulation.coordinateBounds.upperBound
        XCTAssertEqual(Simulation.coordinateBounds.lowerBound, -limit)
        let water = Float(Material.water.rawValue)
        // (edge, block, cells on the limit line, a free-surface cell of the same block, its normal)
        let cases: [(String, [(CellPosition, Material)], [(Int, Int)], (Int, Int), SIMD2<Float>)] = [
            (
                "east", Self.block(x: (limit - 5)...limit, y: -35...(-30), .water),
                (-35...(-30)).map { (limit, $0) }, (limit - 1, -30), SIMD2(0, -4)
            ),
            (
                "west", Self.block(x: (-limit)...(-limit + 5), y: -35...(-30), .water),
                (-35...(-30)).map { (-limit, $0) }, (-limit + 1, -30), SIMD2(0, -4)
            ),
            (
                "north", Self.block(x: -3...2, y: (limit - 5)...limit, .water),
                (-3...2).map { ($0, limit) }, (-3, limit - 2), SIMD2(-4, 0)
            ),
            (
                "south", Self.block(x: -3...2, y: (-limit)...(-limit + 5), .water),
                (-3...2).map { ($0, -limit) }, (-3, -limit + 2), SIMD2(-4, 0)
            )
        ]
        for (name, cells, onLimit, control, normal) in cases {
            let scene = try GlintScene(cells, center: CellPosition(x: onLimit[0].0, y: onLimit[0].1))
            let glint = scene.masks.glint
            for (x, y) in onLimit {
                XCTAssertEqual(glint[scene.index(x, y)], .zero, "\(name): (\(x), \(y)) borders the world limit")
            }
            XCTAssertEqual(
                glint[scene.index(control.0, control.1)], SIMD4(normal.x, normal.y, water, 1),
                "\(name): the same pool glints away from the limit"
            )
        }
    }

    /// The glint term is exactly zero for a light level with the surface
    /// (cos = 0), below it, hard-shadowed by a rock wall, and on the cell itself.
    func testZeroTermCases() throws {
        let slab = Self.block(x: -20...20, y: -35...(-30), .water)
        // 36 cells of rock: past `maxEffectiveDepth`, so the hard shadow is total.
        let wall = Self.block(x: -56...(-21), y: -29...0, .solid)
        let open = try GlintScene(slab)
        let walled = try GlintScene(slab + wall)
        let topRow = (-19...19).map { ($0, -30) }

        let level = Self.light(1, -50, -30, radius: 60, intensity: 0.8, softness: 2)
        let below = Self.light(2, 0, -50, radius: 40, intensity: 0.8, softness: 2)
        let shadowed = Self.light(3, -60, -10, radius: 60, intensity: 0.8, softness: 0)
        let onCell = Self.light(4, 0, -30, radius: 30, intensity: 0.8, softness: 2)
        // Lit controls: without them a dark texel would pass the zero-glint check.
        // The level light runs along the pool, so only its near end is lit well.
        for (name, light, texels) in [("level", level, Array(topRow.prefix(8))), ("below", below, topRow)] {
            let plain = open.map([light], strength: 0)
            for (x, y) in texels {
                XCTAssertGreaterThan(plain[open.index(x, y) * 4 + 2], 8, "\(name): (\(x), \(y)) must be lit")
            }
        }
        let cases: [(String, GlintScene, RenderLightSource, [(Int, Int)])] = [
            ("level", open, level, topRow),
            ("below", open, below, topRow),
            ("hard shadow", walled, shadowed, topRow),
            ("on the cell", open, onCell, [(0, -30)])
        ]
        for (name, scene, light, texels) in cases {
            let glinting = scene.map([light], strength: 1)
            let plain = scene.map([light], strength: 0)
            for (x, y) in texels {
                let offset = scene.index(x, y) * 4
                XCTAssertEqual(
                    Array(glinting[offset..<offset + 4]), Array(plain[offset..<offset + 4]),
                    "\(name): (\(x), \(y)) must get no glint"
                )
            }
        }
        XCTAssertEqual(open.map([onCell], strength: 0)[open.index(0, -30) * 4 + 3], 255, "the on-cell light lights its cell")
        for (x, y) in topRow {
            XCTAssertEqual(walled.map([shadowed], strength: 0)[walled.index(x, y) * 4 + 3], 0, "(\(x), \(y)) is in full shadow")
        }

        // Positive control: the same light without the wall glints on every texel.
        let glinting = open.map([shadowed], strength: 1)
        let plain = open.map([shadowed], strength: 0)
        for (x, y) in topRow {
            let blue = open.index(x, y) * 4 + 2
            XCTAssertGreaterThan(glinting[blue], plain[blue], "(\(x), \(y)) glints without the wall")
        }
    }

    /// On the parity fixture, strength 1 and 0 differ only on surface texels
    /// derived from the scene's cells (not from the glint mask), the mask flags
    /// exactly those texels, and strength 0 equals an empty glint mask.
    func testStrengthSeamTouchesOnlySurface() throws {
        let fixture = try LightingFixtureScene()
        let width = fixture.width
        let height = fixture.height
        let center = fixture.viewport.center
        func material(_ column: Int, _ row: Int) throws -> Material {
            try fixture.snapshot.material(at: CellPosition(
                x: center.x + column - width / 2,
                y: center.y + height / 2 - 1 - row
            ))
        }
        func isClear(_ material: Material) -> Bool { MaterialOptics.of(material).penetrationDepth == nil }

        var expected = Set<Int>()
        for row in 1..<(height - 1) {
            for column in 1..<(width - 1) {
                guard try MaterialOptics.of(material(column, row)).reflectionTint != .zero else { continue }
                var hasClearEdge = false
                var normal = SIMD2<Int>.zero
                for deltaRow in -1...1 {
                    for deltaColumn in -1...1 where deltaColumn != 0 || deltaRow != 0 {
                        guard try isClear(material(column + deltaColumn, row + deltaRow)) else { continue }
                        let isEdge = deltaColumn == 0 || deltaRow == 0
                        hasClearEdge = hasClearEdge || isEdge
                        normal &+= SIMD2(deltaColumn, deltaRow) &* (isEdge ? 2 : 1)
                    }
                }
                if hasClearEdge, normal != .zero {
                    expected.insert(row * width + column)
                }
            }
        }
        XCTAssertEqual(expected.count, 2 * 25 + 2 * 11, "the fixture pool's rim")

        let tileLists = LightTileLists(lights: fixture.packedLights, width: width, height: height)
        func map(strength: Float) -> [UInt8] {
            LightingPass.lightMap(
                packedLights: fixture.packedLights,
                tileLists: tileLists,
                attenuationMask: fixture.attenuationMask,
                glintMask: fixture.glintMask,
                width: width,
                height: height,
                glintStrength: strength
            )
        }
        let glinting = map(strength: 1)
        let plain = map(strength: 0)
        let differing = Set((0..<(width * height)).filter { index in
            (0..<3).contains { glinting[index * 4 + $0] != plain[index * 4 + $0] }
        })
        XCTAssertFalse(differing.isEmpty)
        XCTAssertTrue(differing.isSubset(of: expected), "glint off the surface: \(differing.subtracting(expected).sorted())")
        let flagged = Set((0..<(width * height)).filter {
            LightGlintMask.flags(fixture.glintMask[$0]) & LightGlintMask.surfaceFlag != 0
        })
        XCTAssertEqual(flagged, expected)
        XCTAssertEqual(plain, LightingPass.lightMap(
            packedLights: fixture.packedLights,
            attenuationMask: fixture.attenuationMask,
            glintMask: LightGlintMask.empty(width: width, height: height),
            width: width,
            height: height
        ))
    }

    /// Same distance (61 cells), so the same falloff and clear path: a grazing
    /// light glints far more than one straight overhead, equally from both sides.
    func testGrazingLightGlintsMoreThanOverhead() throws {
        let scene = try GlintScene(Self.block(x: -20...20, y: -35...(-30), .water))
        let target = scene.index(0, -30) * 4 + 2
        func gain(_ x: Int, _ y: Int) -> Int {
            let light = Self.light(1, x, y, radius: 100, intensity: 0.6, softness: 2)
            return Int(scene.map([light], strength: 1)[target]) - Int(scene.map([light], strength: 0)[target])
        }
        let overhead = gain(0, 31)
        let right = gain(60, -19)
        let left = gain(-60, -19)
        XCTAssertGreaterThan(right, overhead)
        XCTAssertGreaterThan(left, overhead)
        XCTAssertLessThanOrEqual(abs(right - left), 1, "left \(left), right \(right)")
    }

    /// Both `FixturePixels` light-map entry points hand `residentChunks` to the
    /// glint: a pool under a non-resident chunk loses its surface glint.
    func testFixturePixelsForwardResidentChunks() throws {
        // Chunk (-1, -2) holds the water; the air above it is chunk (-1, -1).
        let scene = try GlintScene(
            Self.block(x: -40...(-20), y: -80...(-65), .water), center: CellPosition(x: -30, y: -70)
        )
        var inView = Set<ChunkPosition>()
        for row in 0..<scene.height {
            for column in 0..<scene.width {
                inView.insert(ChunkPosition(cell: scene.cell(column: column, row: row)))
            }
        }
        let withoutAir = inView.subtracting([ChunkPosition(x: -1, y: -1)])
        XCTAssertLessThan(withoutAir.count, inView.count)
        let character = FixtureCharacter(position: CellPosition(x: -32, y: -49))
        let frame = RenderFrame(
            materialDirtyRects: [], creatures: [], particleEmitters: [],
            lightSources: [Self.light(1, -30, -45, radius: 60, intensity: 0.6, softness: 2)],
            camera: CameraData(targetCenter: SIMD2<Float>(-30, -70)), tick: 0
        )
        let entryPoints: [(String, (Set<ChunkPosition>?) -> [UInt8])] = [
            ("lightMap", {
                FixturePixels.lightMap(
                    snapshot: scene.snapshot, viewport: scene.viewport, character: character, residentChunks: $0
                )
            }),
            ("lightMapFromRenderFrame", {
                FixturePixels.lightMapFromRenderFrame(
                    renderFrame: frame, viewport: scene.viewport, snapshot: scene.snapshot, residentChunks: $0
                )
            })
        ]
        for (name, map) in entryPoints {
            let unmasked = map(nil)
            let masked = map(withoutAir)
            XCTAssertEqual(map(inView), unmasked, "\(name): every chunk resident equals no mask")
            for x in -39...(-21) {
                let blue = scene.index(x, -65) * 4 + 2
                XCTAssertGreaterThan(unmasked[blue], masked[blue], "\(name): (\(x), -65) must lose its glint")
            }
        }
    }

    #if canImport(Metal)
    /// The shipping kernel reproduces the CPU glint on a flat and a stepped pool.
    func testGlintKernelMatchesCPU() throws {
        let kernel = try LightingMetalHarness.Kernel(device: LightingMetalHarness.device())
        var stepped: [(CellPosition, Material)] = []
        for step in 0..<3 {
            stepped += Self.block(x: (-6 + 4 * step)...(-3 + 4 * step), y: -40...(-30 + 4 * step), .water)
        }
        let scenes: [(String, [(CellPosition, Material)], RenderLightSource)] = [
            (
                "flat", Self.block(x: -20...20, y: -35...(-30), .water),
                Self.light(5, -60, -27, radius: 60, intensity: 0.6, softness: 1)
            ),
            ("stepped", stepped, Self.light(5, -50, -18, radius: 60, intensity: 0.6, softness: 1))
        ]
        var brightened = 0
        for (name, cells, grazing) in scenes {
            let scene = try GlintScene(cells)
            let lights = [
                Self.light(1, -10, -5, radius: 40, intensity: 0.8, softness: 2),
                Self.light(2, 15, -8, radius: 35, intensity: 0.7, softness: 0),
                Self.light(3, 0, 0, color: SIMD3(1, 0.1, 0.1), radius: 50, intensity: 0.7, softness: 0),
                Self.light(4, 25, -15, color: SIMD3(0.2, 0.4, 1), radius: 30, intensity: 0.9, softness: 3.5),
                grazing
            ]
            for (label, sources) in lights.map({ ("light \($0.id)", [$0]) }) + [("all lights", lights)] {
                let packed = scene.packed(sources)
                let tileLists = LightTileLists(lights: packed, width: scene.width, height: scene.height)
                let cpu = scene.map(sources, strength: 1)
                XCTAssertEqual(cpu, scene.map(sources, strength: 1), "\(name) \(label): CPU runs differ")
                let cpuPlain = scene.map(sources, strength: 0)
                func gpu(_ glint: [LightGlintMask.Texel]) throws -> [UInt8] {
                    try kernel.run(
                        lights: packed, tileLists: tileLists, mask: scene.masks.attenuation, glint: glint,
                        width: scene.width, height: scene.height
                    ).bytes
                }
                let gpuGlint = try gpu(scene.masks.glint)
                let gpuPlain = try gpu(LightGlintMask.empty(width: scene.width, height: scene.height))
                XCTAssertEqual(gpuGlint.count, cpu.count)
                let maxDifference = zip(gpuGlint, cpu).map { abs(Int($0) - Int($1)) }.max() ?? 0
                XCTAssertLessThanOrEqual(maxDifference, 2, "\(name) \(label): GPU and CPU differ by \(maxDifference)/255")
                for index in 0..<cpu.count where index % 4 != 3 && Int(cpu[index]) - Int(cpuPlain[index]) > 4 {
                    brightened += 1
                    XCTAssertGreaterThan(gpuGlint[index], gpuPlain[index], "\(name) \(label): GPU misses the glint at byte \(index)")
                }
            }
        }
        XCTAssertGreaterThan(brightened, 0, "the scenes must glint by more than 4/255 somewhere")
    }
    #endif

    private static func block(x: ClosedRange<Int>, y: ClosedRange<Int>, _ material: Material) -> [(CellPosition, Material)] {
        y.flatMap { cellY in x.map { (CellPosition(x: $0, y: cellY), material) } }
    }

    private static func light(
        _ id: UInt64,
        _ x: Int,
        _ y: Int,
        color: SIMD3<Float> = SIMD3(1, 1, 1),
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
}

/// A 128 x 72 viewport over a physics-free snapshot, with its masks (no
/// residency mask) and light maps at a chosen glint strength.
private struct GlintScene {
    let snapshot: SimulationSnapshot
    let viewport: FixtureViewport
    let masks: (attenuation: [LightAttenuationMask.Texel], glint: [LightGlintMask.Texel])

    var width: Int { viewport.columns }
    var height: Int { viewport.rows }

    init(_ cells: [(CellPosition, Material)], center: CellPosition = CellPosition(x: 0, y: 0)) throws {
        snapshot = try LightingFixtureScene.snapshot(cells)
        viewport = try XCTUnwrap(FixtureViewport(
            drawableWidth: 1280, drawableHeight: 720, center: center, longEdgeCells: 128
        ))
        masks = LightingPass.lightMasks(snapshot: snapshot, viewport: viewport, residentChunks: nil)
    }

    func masks(residentChunks: Set<ChunkPosition>?) -> (attenuation: [LightAttenuationMask.Texel], glint: [LightGlintMask.Texel]) {
        LightingPass.lightMasks(snapshot: snapshot, viewport: viewport, residentChunks: residentChunks)
    }

    /// Texel index of world cell (`x`, `y`).
    func index(_ x: Int, _ y: Int) -> Int {
        (height / 2 - 1 - (y - viewport.center.y)) * width + x - viewport.center.x + width / 2
    }

    func cell(column: Int, row: Int) -> CellPosition {
        CellPosition(x: viewport.center.x + column - width / 2, y: viewport.center.y + height / 2 - 1 - row)
    }

    func packed(_ sources: [RenderLightSource]) -> [GPULight] {
        LightingPass.packedLights(
            from: sources,
            camera: LightingPass.projectionCamera(for: nil, viewport: viewport),
            width: width,
            height: height
        )
    }

    func map(_ sources: [RenderLightSource], strength: Float) -> [UInt8] {
        let lights = packed(sources)
        return LightingPass.lightMap(
            packedLights: lights,
            tileLists: LightTileLists(lights: lights, width: width, height: height),
            attenuationMask: masks.attenuation,
            glintMask: masks.glint,
            width: width,
            height: height,
            glintStrength: strength
        )
    }
}
