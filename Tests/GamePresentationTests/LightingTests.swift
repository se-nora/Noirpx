import XCTest
import GamePresentation
@testable import SimulationCore

final class LightingTests: XCTestCase {
    private let viewport = FixtureViewport(
        drawableWidth: 41,
        drawableHeight: 41,
        center: CellPosition(x: 0, y: 0),
        longEdgeCells: 41
    )!

    func testPointLightStaysFullThroughRadiusThenSmoothlyFadesToDoubleRadius() throws {
        let snapshot = try makeSnapshot([])
        let light = makeLight(position: CellPosition(x: 0, y: 0), radius: 5, intensity: 0.4)
        let map = lightMap([light], snapshot: snapshot)
        let source = pixel(map, at: CellPosition(x: 0, y: 0))
        let atRadius = pixel(map, at: CellPosition(x: 5, y: 0))
        let nearFade = pixel(map, at: CellPosition(x: 6, y: 0))
        let middleFade = pixel(map, at: CellPosition(x: 7, y: 0))
        let atOuterRadius = pixel(map, at: CellPosition(x: 10, y: 0))
        let beyondOuterRadius = pixel(map, at: CellPosition(x: 11, y: 0))

        XCTAssertEqual(source.red, 102)
        XCTAssertEqual(atRadius.red, source.red, "Configured intensity holds through the radius")
        XCTAssertGreaterThan(nearFade.red, middleFade.red)
        XCTAssertGreaterThan(middleFade.red, atOuterRadius.red)
        XCTAssertGreaterThan(nearFade.red, 0)
        XCTAssertEqual(atOuterRadius.red, 0)
        XCTAssertEqual(beyondOuterRadius.red, 0)
    }

    func testEverySemanticPointLightKindAccumulatesButAmbientDoesNot() throws {
        let snapshot = try makeSnapshot([])
        let pointKinds: [RenderLightSource.LightType] = [.point, .fire, .lava, .spell, .player, .creature]
        for type in pointKinds {
            let map = lightMap([makeLight(position: CellPosition(x: 0, y: 0), radius: 5, type: type)],
                               snapshot: snapshot)
            XCTAssertEqual(pixel(map, at: CellPosition(x: 0, y: 0)).red, 255, "\(type) should accumulate")
        }
        let ambient = makeLight(position: CellPosition(x: 0, y: 0), radius: 5, type: .ambient)
        XCTAssertEqual(pixel(lightMap([ambient], snapshot: snapshot), at: CellPosition(x: 0, y: 0)).red, 0)
    }

    // MARK: - Composite (criterion 1)

    func testMultiplicativeCompositeFormula() {
        func lit(base: [UInt8], light: [UInt8], ambient: Float) -> [UInt8] {
            var pixels = base + [255]
            FixturePixels.applyLightMap(to: &pixels, lightMap: light + [255], width: 1, height: 1, ambient: ambient)
            return Array(pixels.prefix(3))
        }
        let white: [UInt8] = [255, 255, 255]
        let ochre: [UInt8] = [200, 120, 40]
        XCTAssertEqual(lit(base: ochre, light: white, ambient: 0.15), ochre, "Full white light shows the base colour")
        XCTAssertEqual(lit(base: ochre, light: white, ambient: 0), ochre)
        XCTAssertEqual(lit(base: white, light: [255, 0, 0], ambient: 0), [255, 0, 0], "Red light on white is red")
        XCTAssertEqual(lit(base: white, light: [255, 0, 0], ambient: 0.15), [255, 38, 38])
        XCTAssertEqual(lit(base: ochre, light: [0, 0, 0], ambient: 0.15), [30, 18, 6])
        XCTAssertEqual(lit(base: white, light: [0, 0, 0], ambient: 1), white)

        // Exhaustive grid: never brighter than the base and within one step of
        // base * clamp(ambient + light, 0, 1).
        for ambient: Float in [0, 0.15, 1] {
            for base in stride(from: 0, through: 255, by: 5) {
                for light in stride(from: 0, through: 255, by: 5) {
                    let result = lit(base: [UInt8(base), 0, 0], light: [UInt8(light), 0, 0], ambient: ambient)[0]
                    let expected = Double(base) * min(max(Double(ambient) + Double(light) / 255, 0), 1)
                    XCTAssertLessThanOrEqual(Int(result), base, "base \(base) light \(light) ambient \(ambient)")
                    XCTAssertEqual(Double(result), expected, accuracy: 1, "base \(base) light \(light) ambient \(ambient)")
                }
            }
        }
    }

    // MARK: - Depth-squared penetration (criteria 4, 5)

    func testPenetrationFollowsInverseSquareDepth() throws {
        let snapshot = try makeSnapshot((0...12).map { (CellPosition(x: $0, y: 0), Material.solid) })
        let light = makeLight(position: CellPosition(x: -15, y: 0), radius: 40)
        let map = lightMap([light], snapshot: snapshot)
        let expected: [UInt8] = [204, 78, 35, 19, 12, 8, 6, 4, 3]
        var previous = UInt8.max
        for (depth, byte) in expected.enumerated() {
            let red = pixel(map, at: CellPosition(x: depth, y: 0)).red
            XCTAssertEqual(Int(red), Int(byte), accuracy: 1, "wall cell \(depth)")
            XCTAssertLessThanOrEqual(red, previous, "transmission must not increase with depth")
            previous = red
        }
        for depth in 0..<9 {
            let effectiveDepth = Float(depth) + 0.5
            XCTAssertEqual(
                LightingPass.transmission(effectiveDepth: effectiveDepth),
                1 / (1 + effectiveDepth * effectiveDepth)
            )
        }
    }

    func testDiagonalUsesEuclideanLength() throws {
        var cells: [(CellPosition, Material)] = []
        for x in 3...12 {
            for y in -2...10 {
                cells.append((CellPosition(x: x, y: y), .solid))
            }
        }
        let snapshot = try makeSnapshot(cells)
        let map = lightMap([makeLight(position: CellPosition(x: 0, y: 0), radius: 40)], snapshot: snapshot)
        // (6, 6): 3.5 cells of x inside rock along the diagonal = 3.5 * sqrt(2) cells of path.
        XCTAssertEqual(Int(pixel(map, at: CellPosition(x: 6, y: 6)).red), 10, accuracy: 1)
        // (6, 0): 3.5 cells of path along the axis.
        XCTAssertEqual(Int(pixel(map, at: CellPosition(x: 6, y: 0)).red), 19, accuracy: 1)
    }

    func testOriginCellExcludedTargetCellCounts() throws {
        let snapshot = try makeSnapshot([(CellPosition(x: 3, y: 0), .solid)])
        let map = lightMap([makeLight(position: CellPosition(x: 0, y: 0), radius: 40)], snapshot: snapshot)
        XCTAssertEqual(pixel(map, at: CellPosition(x: 3, y: 0)).red, 204, "Single solid target: T = 0.8")
        XCTAssertEqual(pixel(map, at: CellPosition(x: 4, y: 0)).red, 128, "Behind one solid cell: T = 0.5")

        let buried = try makeSnapshot([(CellPosition(x: 0, y: 0), .solid)])
        let buriedMap = lightMap([makeLight(position: CellPosition(x: 0, y: 0), radius: 40)], snapshot: buried)
        XCTAssertEqual(pixel(buriedMap, at: CellPosition(x: 0, y: 0)).red, 255, "The light's own cell never attenuates")
        XCTAssertEqual(pixel(buriedMap, at: CellPosition(x: 2, y: 0)).red, 255)
    }

    func testWallThicknessFarSideTransmission() throws {
        for thickness in [1, 2, 4, 8] {
            let snapshot = try makeSnapshot((0..<thickness).map { (CellPosition(x: $0, y: 0), Material.solid) })
            let map = lightMap([makeLight(position: CellPosition(x: -5, y: 0), radius: 40)], snapshot: snapshot)
            let farSide = pixel(map, at: CellPosition(x: thickness + 1, y: 0)).red
            let expected = 1 / (1 + Float(thickness * thickness))
            let rayValue = wallRayTransmission(thickness: thickness)
            print("WALL_FAR_SIDE thickness=\(thickness) T=\(rayValue) byte=\(farSide)")
            XCTAssertEqual(rayValue, expected, accuracy: 1e-6, "thickness \(thickness)")
            XCTAssertEqual(Int(farSide), Int((expected * 255).rounded()), accuracy: 1, "thickness \(thickness)")
        }
        XCTAssertGreaterThan(wallRayTransmission(thickness: 31), 0, "D = 31 is still above the cutoff")
        XCTAssertEqual(wallRayTransmission(thickness: 32), 0, "D = 32 is past the cutoff: full shadow")
    }

    // MARK: - Material table (criterion 6)

    func testLiquidsAttenuateLessThanSolidsGasesDoNotDim() throws {
        // Glass is semi-transparent (penetrationDepth 4) and breaks the "solids are opaque" assumption.
        // It is excluded from the solids list for this assertion.
        let solids: [Material] = [.solid, .sand, .pitch, .ice, .gunpowder, .gold, .sanctuaryWall, .crystal,
                                  .corpse, .bone, .ash, .sandstone, .denseRock, .volcanicRock, .permafrost,
                                  .coal, .topsoil, .wood, .metal]
        let liquids: [Material] = [.water, .oil, .lava, .acid, .blood, .slime, .magicLiquid]
        let clear: [Material] = [.empty, .fire, .steam]
        let semiTransparent: [Material] = [.glass]
        let allCases = solids + liquids + clear + semiTransparent
        XCTAssertEqual(Set(allCases), Set(Material.allCases))
        XCTAssertEqual(allCases.count, Material.allCases.count)

        let solidDepths = try solids.map { try XCTUnwrap(MaterialOptics.of($0).penetrationDepth, "\($0)") }
        let liquidDepths = try liquids.map { try XCTUnwrap(MaterialOptics.of($0).penetrationDepth, "\($0)") }
        XCTAssertLessThan(try XCTUnwrap(solidDepths.max()), try XCTUnwrap(liquidDepths.min()),
                          "Every liquid lets light deeper than every solid (excluding semi-transparent glass)")
        for material in clear {
            XCTAssertNil(MaterialOptics.of(material).penetrationDepth, "\(material)")
        }
        // Glass has high penetration depth (semi-transparent)
        XCTAssertEqual(MaterialOptics.of(.glass).penetrationDepth, 4)
        for material in clear {
            XCTAssertNil(MaterialOptics.of(material).penetrationDepth, "\(material)")
        }

        let light = makeLight(position: CellPosition(x: -8, y: 0), radius: 20, softness: RenderLightSource.defaultShadowSoftness)
        let block = { (material: Material) in
            (-4...(-2)).flatMap { x in (-3...3).map { (CellPosition(x: x, y: $0), material) } }
        }
        let emptyMap = lightMap([light], snapshot: try makeSnapshot([]))
        // Fire is clear: every texel outside the block matches the empty
        // scene, and the glowing block itself only gains the self-light floor.
        let fireMap = lightMap([light], snapshot: try makeSnapshot(block(.fire)))
        let floorByte = UInt8((LightingPass.selfLightFloor * 255).rounded(.toNearestOrEven))
        let fireTexels = Set(block(.fire).map { cell, _ in
            (viewport.rows / 2 - 1 - cell.y + viewport.center.y) * viewport.columns
                + cell.x - viewport.center.x + viewport.columns / 2
        })
        XCTAssertEqual(fireTexels.count, 21)
        for texel in 0..<(viewport.columns * viewport.rows) {
            let offset = texel * 4
            if fireTexels.contains(texel) {
                XCTAssertEqual(Array(fireMap[offset..<(offset + 3)]),
                               emptyMap[offset..<(offset + 3)].map { max($0, floorByte) }, "fire texel \(texel)")
                XCTAssertEqual(fireMap[offset + 3], 255, "fire texel \(texel)")
            } else {
                XCTAssertEqual(fireMap[offset..<(offset + 4)], emptyMap[offset..<(offset + 4)], "fire is clear at \(texel)")
            }
        }
        // Steam does not dim (blue, its untinted channel, is unchanged) but
        // tints: red behind the block drops.
        let steamMap = lightMap([light], snapshot: try makeSnapshot(block(.steam)))
        XCTAssertEqual(stride(from: 2, to: steamMap.count, by: 4).map { steamMap[$0] },
                       stride(from: 2, to: emptyMap.count, by: 4).map { emptyMap[$0] }, "steam keeps blue")
        let behind = CellPosition(x: 0, y: 0)
        XCTAssertLessThan(pixel(steamMap, at: behind).red, pixel(emptyMap, at: behind).red, "steam tints red")
        let throughWater = pixel(lightMap([light], snapshot: try makeSnapshot(block(.water))), at: behind).red
        let throughRock = pixel(lightMap([light], snapshot: try makeSnapshot(block(.solid))), at: behind).red
        XCTAssertGreaterThan(throughWater, throughRock)
    }

    func testLiquidAttenuatesLightWithoutBlockingIt() throws {
        let clearSnapshot = try makeSnapshot([])
        let liquidSnapshot = try makeSnapshot([(CellPosition(x: -1, y: 0), .water)])
        let light = makeLight(position: CellPosition(x: -2, y: 0), radius: 16)
        let clear = pixel(lightMap([light], snapshot: clearSnapshot), at: CellPosition(x: 0, y: 0)).blue
        let throughLiquid = pixel(lightMap([light], snapshot: liquidSnapshot), at: CellPosition(x: 0, y: 0)).blue

        XCTAssertGreaterThan(throughLiquid, 0)
        // One full water cell: D = 1/8, T = 1 / (1 + 1/64); water absorbs no blue.
        XCTAssertEqual(Double(throughLiquid) / Double(clear), 1 / (1 + 1.0 / 64), accuracy: 0.01)
    }

    // MARK: - Soft shadows (criteria 7, 8, 9)

    func testZeroSoftnessIsOneCentreRay() throws {
        let snapshot = try makeSnapshot([
            (CellPosition(x: -4, y: 0), .solid),
            (CellPosition(x: -4, y: 1), .solid),
            (CellPosition(x: 3, y: -2), .water),
            (CellPosition(x: 4, y: -2), .ice)
        ])
        let mask = LightingPass.lightAttenuationMask(snapshot: snapshot, viewport: viewport)
        let camera = LightingPass.projectionCamera(for: nil, viewport: viewport)
        let width = viewport.columns
        let height = viewport.rows
        let hard = makeLight(position: CellPosition(x: -8, y: 1), radius: 30, softness: 0)
        let negativeZero = makeLight(position: CellPosition(x: -8, y: 1), radius: 30, softness: -0.0)
        let packed = try XCTUnwrap(LightingPass.packedLights(from: [hard], camera: camera, width: width, height: height).first)
        let packedNegativeZero = try XCTUnwrap(
            LightingPass.packedLights(from: [negativeZero], camera: camera, width: width, height: height).first
        )
        XCTAssertEqual(packedNegativeZero.shadowSoftness.sign, .minus)
        let lightCellX = Int(packed.positionRadius.x)
        let lightCellY = Int(packed.positionRadius.y)
        let centre = SIMD2<Float>(packed.positionRadius.x + 0.5, packed.positionRadius.y + 0.5)
        for y in 0..<height {
            for x in 0..<width {
                let shadow = LightingPass.shadowTransmission(
                    light: packed, targetX: x, targetY: y, attenuationMask: mask, width: width, height: height
                )
                let ray = LightingPass.rayTransmission(
                    origin: centre, targetX: x, targetY: y, lightCellX: lightCellX, lightCellY: lightCellY,
                    attenuationMask: mask, width: width, height: height
                )
                let negativeZeroShadow = LightingPass.shadowTransmission(
                    light: packedNegativeZero, targetX: x, targetY: y, attenuationMask: mask, width: width, height: height
                )
                for lane in 0..<3 {
                    XCTAssertEqual(shadow[lane].bitPattern, ray[lane].bitPattern, "texel (\(x), \(y)) lane \(lane)")
                    XCTAssertEqual(negativeZeroShadow[lane].bitPattern, ray[lane].bitPattern, "-0.0 texel (\(x), \(y)) lane \(lane)")
                }
            }
        }
        XCTAssertEqual(lightMap([negativeZero], snapshot: snapshot), lightMap([hard], snapshot: snapshot))
    }

    func testPenumbraWidensWithSoftnessAndDistance() throws {
        let penumbraViewport = try XCTUnwrap(FixtureViewport(
            drawableWidth: 1610,
            drawableHeight: 1610,
            center: CellPosition(x: 0, y: 0),
            longEdgeCells: 161
        ))
        var cells: [(CellPosition, Material)] = []
        for x in -45...(-10) {
            for y in -80...0 {
                cells.append((CellPosition(x: x, y: y), .solid))
            }
        }
        let snapshot = try makeSnapshot(cells)
        func map(softness: Float) -> [UInt8] {
            let light = makeLight(position: CellPosition(x: -60, y: 10), radius: 300, softness: softness)
            return LightingPass.lightMap(lightSources: [light], snapshot: snapshot, viewport: penumbraViewport)
        }
        // Penumbra width in a column: texels lit, but less than the clear
        // (unoccluded) byte. The light's radius exceeds every distance here, so
        // the clear byte is 255 everywhere.
        let clearByte: UInt8 = 255
        func penumbraWidth(_ bytes: [UInt8], column worldX: Int) -> Int {
            (-81...79).filter { worldY in
                let red = pixel(bytes, at: CellPosition(x: worldX, y: worldY), viewport: penumbraViewport).red
                return red > 0 && red < clearByte
            }.count
        }
        let softnessValues: [Float] = [0, 2, 4, 8]
        var maps: [Float: [UInt8]] = [:]
        for softness in softnessValues {
            maps[softness] = map(softness: softness)
        }
        let widths = softnessValues.map { penumbraWidth(maps[$0]!, column: 30) }
        print("PENUMBRA_WIDTHS column=30 softness=\(softnessValues) widths=\(widths)")
        for index in 1..<widths.count {
            XCTAssertGreaterThanOrEqual(widths[index], widths[index - 1], "softness \(softnessValues[index])")
        }
        XCTAssertGreaterThan(widths[3], widths[0])
        let soft = maps[4]!
        let near = penumbraWidth(soft, column: 0)
        let far = penumbraWidth(soft, column: 60)
        print("PENUMBRA_DISTANCE softness=4 column0=\(near) column60=\(far)")
        XCTAssertGreaterThan(far, near, "Penumbra widens with distance from the occluder")
        for softness in softnessValues {
            let bytes = maps[softness]!
            XCTAssertEqual(pixel(bytes, at: CellPosition(x: 0, y: -40), viewport: penumbraViewport).red, 0,
                           "Full umbra stays dark at softness \(softness)")
            XCTAssertEqual(pixel(bytes, at: CellPosition(x: 0, y: 40), viewport: penumbraViewport).red, clearByte,
                           "A clear view of the whole disc stays fully lit at softness \(softness)")
        }
    }

    func testInvalidSoftnessSkipsLight() throws {
        let camera = LightingPass.projectionCamera(for: nil, viewport: viewport)
        let width = viewport.columns
        let height = viewport.rows
        for softness: Float in [.nan, .infinity, -.infinity, -1, -Float.leastNonzeroMagnitude] {
            let light = makeLight(position: CellPosition(x: 0, y: 0), radius: 5, softness: softness)
            XCTAssertTrue(
                LightingPass.packedLights(from: [light], camera: camera, width: width, height: height).isEmpty,
                "softness \(softness) is rejected"
            )
            XCTAssertEqual(lightMap([light], snapshot: try makeSnapshot([])), [UInt8](repeating: 0, count: width * height * 4))
        }
        let negativeZero = try XCTUnwrap(LightingPass.packedLights(
            from: [makeLight(position: CellPosition(x: 0, y: 0), radius: 5, softness: -0.0)],
            camera: camera, width: width, height: height
        ).first)
        XCTAssertEqual(negativeZero.shadowSoftness, 0, "-0.0 is a hard shadow")
        let huge = try XCTUnwrap(LightingPass.packedLights(
            from: [makeLight(position: CellPosition(x: 0, y: 0), radius: 5, softness: 1e30)],
            camera: camera, width: width, height: height
        ).first)
        XCTAssertEqual(huge.shadowSoftness, 5, "Softness is clamped to the light radius")
    }

    func testBuiltLightsUseDefaultSoftness() throws {
        let snapshot = try makeSnapshot([(CellPosition(x: -8, y: 0), .fire), (CellPosition(x: 4, y: 0), .lava)])
        let impact = ProjectileSnapshot(
            id: 8,
            blueprintId: "lava_lob",
            position: .fromCells(x: 2, y: 0),
            velocity: .zero,
            gravityFactor: 0,
            maxSpeed: 384,
            lifetimeTicks: 20,
            age: 1,
            hasImpacted: true
        )
        var animationTracking = CreatureAnimationTracking()
        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: FixtureCharacter(position: CellPosition(x: 0, y: 0)),
            witch: nil,
            creatures: [Creature(id: 5, kind: .emberwing, position: CellPosition(x: 8, y: 0))],
            blastFlash: nil,
            projectileSnapshots: [impact],
            debrisSnapshots: [],
            rigidBodySnapshots: [],
            animationTracking: &animationTracking
        )
        XCTAssertEqual(RenderLightSource.defaultShadowSoftness, 1.5)
        for type: RenderLightSource.LightType in [.fire, .lava, .spell, .creature, .player, .ambient] {
            XCTAssertTrue(frame.lightSources.contains { $0.type == type }, "No \(type) light was built")
        }
        for source in frame.lightSources {
            XCTAssertEqual(
                source.shadowSoftness,
                source.type.isAmbient ? 0 : RenderLightSource.defaultShadowSoftness,
                "\(source.type) id \(source.id)"
            )
        }
    }

    func testDiscPatternMatchesVogelFormula() {
        let count = LightingPass.shadowSampleCount
        XCTAssertEqual(LightingPass.shadowDiscOffsets.count, count)
        for (index, offset) in LightingPass.shadowDiscOffsets.enumerated() {
            let radius = ((Double(index) + 0.5) / Double(count)).squareRoot()
            let angle = Double(index) * 2.399963229728653
            XCTAssertEqual(offset.x.bitPattern, Float(radius * cos(angle)).bitPattern, "offset \(index) x")
            XCTAssertEqual(offset.y.bitPattern, Float(radius * sin(angle)).bitPattern, "offset \(index) y")
            XCTAssertLessThan((offset * offset).sum(), 1)
            XCTAssertTrue(LightingShaderSource.metal.contains("float2(\(offset.x)f, \(offset.y)f)"), "offset \(index) in MSL")
        }
        XCTAssertTrue(LightingShaderSource.metal.contains("NOIRPX_SHADOW_SAMPLE_COUNT = \(count);"))
        XCTAssertTrue(LightingShaderSource.metal.contains("NOIRPX_MAX_EFFECTIVE_DEPTH = \(LightingPass.maxEffectiveDepth)f;"))
        XCTAssertEqual(MemoryLayout<GPULight>.size, 48)
        XCTAssertEqual(MemoryLayout<GPULight>.stride, 48)
        XCTAssertEqual(MemoryLayout<GPULight>.offset(of: \GPULight.shadowSoftness), 32)
    }

    // MARK: - Determinism (criterion 10)

    func testRepeatedLightingOutputIsDeterministic() throws {
        let snapshot = try makeSnapshot([
            (CellPosition(x: -3, y: 0), .water),
            (CellPosition(x: -3, y: 1), .oil),
            (CellPosition(x: 2, y: 1), .solid),
            (CellPosition(x: 2, y: 2), .solid)
        ])
        let lights = [
            makeLight(position: CellPosition(x: -8, y: 0), radius: 16, softness: 2),
            makeLight(position: CellPosition(x: 8, y: 4), radius: 12, color: SIMD3<Float>(0.3, 0.7, 1), softness: 3.5)
        ]
        let reference = lightMap(lights, snapshot: snapshot)
        for _ in 0..<4 {
            XCTAssertEqual(lightMap(lights, snapshot: snapshot), reference)
        }
    }

    func testCaveLightMapIsDeterministic() throws {
        let cave = try SharedLightingCave.plain.get()
        for _ in 0..<2 {
            XCTAssertEqual(cave.scene.lightMap(), cave.lightMap, "Parallel cave light map repeats byte for byte")
        }
    }

    func testParallelTilesMatchSerialReference() throws {
        let fixture = try LightingFixtureScene()
        XCTAssertEqual(
            LightingPass.lightMap(
                packedLights: fixture.packedLights,
                attenuationMask: fixture.attenuationMask,
                glintMask: fixture.glintMask,
                width: fixture.width,
                height: fixture.height
            ),
            fixture.serialReferenceLightMap(),
            "Parallel tiles match a serial per-texel pass"
        )
    }

    func testFractionalCameraUsesTheSharedRoundedProjection() throws {
        let snapshot = try makeSnapshot([(CellPosition(x: 1, y: 0), .solid)])
        let fractionalCamera = RenderCamera(
            position: SIMD2<Float>(0.6, 0.6),
            columns: viewport.columns,
            rows: viewport.rows,
            longEdgeCells: FixtureViewport.longEdgeCells
        )
        let roundedCamera = RenderCamera(
            position: SIMD2<Float>(1, 1),
            columns: viewport.columns,
            rows: viewport.rows,
            longEdgeCells: FixtureViewport.longEdgeCells
        )
        let light = makeLight(position: CellPosition(x: 0, y: 0), radius: 15, softness: 1.5)

        XCTAssertEqual(
            LightingPass.projectionCamera(for: fractionalCamera, viewport: viewport),
            roundedCamera
        )
        XCTAssertEqual(
            LightingPass.lightAttenuationMask(snapshot: snapshot, viewport: viewport, camera: fractionalCamera),
            LightingPass.lightAttenuationMask(snapshot: snapshot, viewport: viewport, camera: roundedCamera)
        )
        XCTAssertEqual(
            LightingPass.packedLights(from: [light], camera: fractionalCamera, width: viewport.columns, height: viewport.rows),
            LightingPass.packedLights(from: [light], camera: roundedCamera, width: viewport.columns, height: viewport.rows)
        )
        XCTAssertEqual(
            LightingPass.lightMap(
                lightSources: [light],
                snapshot: snapshot,
                viewport: viewport,
                camera: fractionalCamera
            ),
            LightingPass.lightMap(
                lightSources: [light],
                snapshot: snapshot,
                viewport: viewport,
                camera: roundedCamera
            )
        )
    }

    func testBuiltLightsUseSemanticKindsAndCastOcclusion() throws {
        let snapshot = try makeSnapshot([
            (CellPosition(x: -8, y: 0), .fire),
            (CellPosition(x: -4, y: 0), .lava),
            (CellPosition(x: 0, y: 4), .magicLiquid)
        ])
        let character = FixtureCharacter(position: CellPosition(x: 0, y: 0))
        let emberwing = Creature(id: 77, kind: .emberwing, position: CellPosition(x: 8, y: 0))
        let impact = ProjectileSnapshot(
            id: 8,
            blueprintId: "lava_lob",
            position: .fromCells(x: 4, y: 0),
            velocity: .zero,
            gravityFactor: 0,
            maxSpeed: 384,
            lifetimeTicks: 20,
            age: 1,
            hasImpacted: true
        )
        var animationTracking = CreatureAnimationTracking()
        let frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: character,
            witch: nil,
            creatures: [emberwing],
            blastFlash: nil,
            projectileSnapshots: [impact],
            debrisSnapshots: [],
            rigidBodySnapshots: [],
            animationTracking: &animationTracking
        )

        XCTAssertTrue(frame.lightSources.filter { !$0.type.isAmbient }.allSatisfy(\.castsOcclusion))
        XCTAssertEqual(frame.lightSources.first(where: { $0.type == .ambient })?.color, SIMD3<Float>(repeating: 0.15))
        XCTAssertTrue(frame.lightSources.contains { $0.type == .fire && $0.position == CellPosition(x: -8, y: 0) })
        XCTAssertTrue(frame.lightSources.contains { $0.type == .lava && $0.position == CellPosition(x: -4, y: 0) })
        XCTAssertTrue(frame.lightSources.contains { $0.type == .spell && $0.position == CellPosition(x: 4, y: 0) })
        XCTAssertTrue(frame.lightSources.contains { $0.type == .player && $0.id == 0 })
        XCTAssertTrue(frame.lightSources.contains {
            $0.type == .creature && $0.id == 0x4000_0000_0000_004D
                && $0.position == emberwing.center
        })
        for index in 1..<frame.lightSources.count {
            XCTAssertLessThan(frame.lightSources[index - 1].id, frame.lightSources[index].id)
        }
    }

    // MARK: - Helpers

    private func makeSnapshot(_ materials: [(CellPosition, Material)]) throws -> SimulationSnapshot {
        try LightingFixtureScene.snapshot(materials)
    }

    private func makeLight(
        position: CellPosition,
        radius: Float,
        intensity: Float = 1,
        color: SIMD3<Float> = SIMD3<Float>(repeating: 1),
        type: RenderLightSource.LightType = .point,
        softness: Float = 0
    ) -> RenderLightSource {
        RenderLightSource(
            id: 1,
            type: type,
            position: position,
            color: color,
            radius: radius,
            castsOcclusion: true,
            intensity: intensity,
            shadowSoftness: softness
        )
    }

    private func lightMap(_ sources: [RenderLightSource], snapshot: SimulationSnapshot) -> [UInt8] {
        LightingPass.lightMap(lightSources: sources, snapshot: snapshot, viewport: viewport)
    }

    /// Float transmission through a wall of `thickness` rock cells (depth 1),
    /// from a light two cells before it to the first clear cell behind it.
    private func wallRayTransmission(thickness: Int) -> Float {
        let width = thickness + 6
        var mask = [LightAttenuationMask.Texel](repeating: .zero, count: width)
        for x in 3..<(3 + thickness) {
            mask[x] = MaterialOptics.of(.solid).maskTexel
        }
        return LightingPass.rayTransmission(
            origin: SIMD2<Float>(1.5, 0.5),
            targetX: 3 + thickness,
            targetY: 0,
            lightCellX: 1,
            lightCellY: 0,
            attenuationMask: mask,
            width: width,
            height: 1
        ).x
    }

    private func pixel(_ bytes: [UInt8], at position: CellPosition) -> (red: UInt8, green: UInt8, blue: UInt8) {
        pixel(bytes, at: position, viewport: viewport)
    }

    private func pixel(
        _ bytes: [UInt8],
        at position: CellPosition,
        viewport: FixtureViewport
    ) -> (red: UInt8, green: UInt8, blue: UInt8) {
        let x = position.x - viewport.center.x + viewport.columns / 2
        let y = viewport.rows / 2 - 1 - position.y + viewport.center.y
        let offset = (y * viewport.columns + x) * 4
        return (bytes[offset], bytes[offset + 1], bytes[offset + 2])
    }
}

/// 128 x 72 lighting fixture shared by the CPU determinism test and the Metal
/// parity test: a rock wall, a 36-cell-thick block, a water pool, an ice
/// column, white soft (2), red hard (0), and blue soft (3.5) lights, a light
/// inside the water, an off-screen light, a non-occluding light, and invalid
/// lights that packing must drop. Diagonal rays cross the block corners.
struct LightingFixtureScene {
    let snapshot: SimulationSnapshot
    let viewport: FixtureViewport
    let sources: [RenderLightSource]
    let packedLights: [GPULight]
    let attenuationMask: [LightAttenuationMask.Texel]
    let glintMask: [LightGlintMask.Texel]

    var width: Int { viewport.columns }
    var height: Int { viewport.rows }

    init() throws {
        var cells: [(CellPosition, Material)] = []
        for y in -20...20 {
            for x in -22...(-20) {
                cells.append((CellPosition(x: x, y: y), .solid))
            }
        }
        for y in -30...(-10) {
            for x in 20...55 {
                cells.append((CellPosition(x: x, y: y), .solid))
            }
        }
        for y in -32...(-20) {
            for x in -12...12 {
                cells.append((CellPosition(x: x, y: y), .water))
            }
        }
        for y in 8...20 {
            for x in 0...3 {
                cells.append((CellPosition(x: x, y: y), .ice))
            }
        }
        snapshot = try Self.snapshot(cells)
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
            softness: Float,
            occludes: Bool = true,
            type: RenderLightSource.LightType = .point
        ) -> RenderLightSource {
            RenderLightSource(
                id: id,
                type: type,
                position: CellPosition(x: x, y: y),
                color: color,
                radius: radius,
                castsOcclusion: occludes,
                intensity: intensity,
                shadowSoftness: softness
            )
        }
        sources = [
            light(1, -40, 0, color: SIMD3(1, 1, 1), radius: 40, intensity: 0.8, softness: 2),
            light(2, 0, 0, color: SIMD3(1, 0.1, 0.1), radius: 30, intensity: 0.7, softness: 0),
            light(3, 10, 25, color: SIMD3(0.2, 0.4, 1), radius: 25, intensity: 0.9, softness: 3.5),
            light(4, 0, -25, color: SIMD3(0.3, 1, 0.6), radius: 15, intensity: 0.6, softness: 1.5),
            light(5, -80, 10, color: SIMD3(1, 0.8, 0.5), radius: 30, intensity: 0.5, softness: 2),
            light(6, 30, 20, color: SIMD3(0.9, 0.9, 0.2), radius: 12, intensity: 0.5, softness: 2, occludes: false),
            light(7, 40, 0, color: SIMD3(1, 1, 1), radius: .nan, intensity: 1, softness: 1),
            light(8, 40, 0, color: SIMD3(1, 1, 1), radius: 10, intensity: -1, softness: 1),
            light(9, 40, 0, color: SIMD3(1, 1, 1), radius: 10, intensity: 1, softness: .nan),
            light(10, 40, 0, color: SIMD3(1, 1, 1), radius: 10, intensity: 1, softness: -1),
            light(11, 40, 0, color: SIMD3(1, 1, 1), radius: 10, intensity: 1, softness: 0, type: .ambient),
            light(12, 40, 0, color: SIMD3(1, .infinity, 1), radius: 10, intensity: 1, softness: 0)
        ]
        let camera = LightingPass.projectionCamera(for: nil, viewport: viewport)
        packedLights = LightingPass.packedLights(
            from: sources, camera: camera, width: viewport.columns, height: viewport.rows
        )
        let masks = LightingPass.lightMasks(snapshot: snapshot, viewport: viewport, residentChunks: nil)
        attenuationMask = masks.attenuation
        glintMask = masks.glint
    }

    /// Serial per-texel reference for this fixture's lights and masks.
    func serialReferenceLightMap() -> [UInt8] {
        Self.serialReferenceLightMap(
            lights: packedLights, mask: attenuationMask, glint: glintMask, width: width, height: height
        )
    }

    /// Serial per-texel reference: lights outer, texels inner, single-threaded.
    /// On the lava scene this takes seconds; run with -c release (GamePresentation
    /// is -O in Debug too, but the test target is not). Built only from the
    /// public per-ray helpers and the public reflection optics; the glint term
    /// repeats the light map's products in the same order. The glint flags are
    /// decoded inline and emitting texels raised to `selfLightFloor`.
    static func serialReferenceLightMap(
        lights: [GPULight],
        mask attenuationMask: [LightAttenuationMask.Texel],
        glint glintMask: [LightGlintMask.Texel],
        width: Int,
        height: Int
    ) -> [UInt8] {
        let materials = Dictionary(uniqueKeysWithValues: Material.allCases.map { (Float($0.rawValue), $0) })
        var accumulated = [SIMD3<Float>](repeating: .zero, count: width * height)
        for light in lights {
            let radius = light.positionRadius.z
            let outerRadius = radius * 2
            for y in 0..<height {
                for x in 0..<width {
                    let deltaX = Float(x) - light.positionRadius.x
                    let deltaY = Float(y) - light.positionRadius.y
                    let distanceSquared = deltaX * deltaX + deltaY * deltaY
                    guard distanceSquared < outerRadius * outerRadius else { continue }
                    var transmission = SIMD3<Float>(repeating: 1)
                    if light.positionRadius.w > 0.5 {
                        transmission = LightingPass.shadowTransmission(
                            light: light, targetX: x, targetY: y,
                            attenuationMask: attenuationMask, width: width, height: height
                        )
                        guard transmission.max() > 0 else { continue }
                    }
                    let falloff = LightingPass.pointLightFalloff(distanceSquared: distanceSquared, radius: radius)
                    let color = SIMD3<Float>(light.colorIntensity.x, light.colorIntensity.y, light.colorIntensity.z)
                    let arriving = color * ((light.colorIntensity.w * falloff) * transmission)
                    accumulated[y * width + x] += arriving
                    let surface = glintMask[y * width + x]
                    let isSurface = UInt32(surface.w + 0.5) & 1 != 0
                    guard isSurface, distanceSquared > 0,
                          let material = materials[surface.z] else { continue }
                    let normalLength = (surface.x * surface.x + surface.y * surface.y).squareRoot()
                    let cosTheta = (surface.x * -deltaX + surface.y * -deltaY)
                        / (normalLength * distanceSquared.squareRoot())
                    guard cosTheta > 0 else { continue }
                    let optics = MaterialOptics.of(material)
                    let r0 = optics.reflectanceAtNormalIncidence
                    let complement = 1 - cosTheta
                    let complementSquared = complement * complement
                    let reflectance = r0 + (1 - r0) * (complementSquared * complementSquared * complement)
                    accumulated[y * width + x] += arriving * ((LightingPass.glintStrength * reflectance)
                        * optics.reflectionTint)
                }
            }
        }
        func byte(_ value: Float) -> UInt8 {
            UInt8((min(1, max(0, value)) * 255).rounded(.toNearestOrEven))
        }
        let floor = LightingPass.selfLightFloor
        return accumulated.indices.flatMap { index -> [UInt8] in
            var color = accumulated[index]
            // Flag 2: an emitting cell, raised to the self-light floor.
            if UInt32(glintMask[index].w + 0.5) & 2 != 0 {
                color = SIMD3(
                    max(min(max(color.x, 0), 1), floor),
                    max(min(max(color.y, 0), 1), floor),
                    max(min(max(color.z, 0), 1), floor)
                )
            }
            return [byte(color.x), byte(color.y), byte(color.z), color.x > 0 || color.y > 0 || color.z > 0 ? 255 : 0]
        }
    }

    /// Snapshot holding `materials` with physics kept away from them.
    static func snapshot(_ materials: [(CellPosition, Material)]) throws -> SimulationSnapshot {
        var simulation = Simulation(seed: 817)
        var remaining = materials[...]
        repeat {
            let batch = remaining.prefix(Simulation.maxSpellCommandsPerTick)
            remaining = remaining.dropFirst(batch.count)
            let tick = simulation.snapshot.tick + 1
            for (position, material) in batch {
                try simulation.enqueue(.init(tick: tick, position: position, material: material))
            }
            try simulation.advance(activeChunks: ChunkRegion(x: 1000...1000, y: 1000...1000))
        } while !remaining.isEmpty
        return simulation.snapshot
    }
}

/// Real 509 x 318 cave frame (seed 0x123456789ABCDEF0), optionally with a
/// 120 x 24 lava block below the camera, used by the determinism test, the
/// Metal parity test, and the lighting benchmark.
struct LightingCaveScene {
    let snapshot: SimulationSnapshot
    let frame: RenderFrame
    let viewport: FixtureViewport
    let camera: RenderCamera

    init(withLavaBlock: Bool) throws {
        let config = CaveBiomeRoster.config(forLevel: 1, height: 256)
        var run = try CaveRun(seed: 0x1234_5678_9ABC_DEF0, width: 512, height: 256, level: 1, biomeConfig: config)
        try run.advance(horizontal: 0, jump: false, heldJump: false, activeChunks: nil)
        var simulation = run.simulation
        if withLavaBlock {
            // The spawn sits near the west wall, so the block starts at the
            // camera column and extends east. Physics stays off while the block
            // is painted (in batches within the per-tick command budget) so the
            // cold lava does not solidify before it is lit.
            let center = run.character.cameraCenter
            var cells: [CellPosition] = []
            for y in (center.y - 60)..<(center.y - 36) {
                for x in center.x..<(center.x + 120) {
                    cells.append(CellPosition(x: x, y: y))
                }
            }
            for batchStart in stride(from: 0, to: cells.count, by: Simulation.maxSpellCommandsPerTick) {
                let tick = simulation.snapshot.tick + 1
                for position in cells[batchStart..<min(cells.count, batchStart + Simulation.maxSpellCommandsPerTick)] {
                    try simulation.enqueue(SimulationCommand(tick: tick, position: position, material: .lava))
                }
                try simulation.advance(activeChunks: ChunkRegion(x: 1000...1000, y: 1000...1000))
            }
        }
        let snapshot = simulation.snapshot
        var animationTracking = CreatureAnimationTracking()
        frame = RenderFrameBuilder.make(
            snapshot: snapshot,
            previousSnapshot: nil,
            character: run.character,
            witch: nil,
            creatures: run.creatures,
            blastFlash: snapshot.blastFlash,
            projectileSnapshots: snapshot.projectiles,
            debrisSnapshots: snapshot.debris,
            rigidBodySnapshots: snapshot.rigidBodies,
            animationTracking: &animationTracking
        )
        self.snapshot = snapshot
        let center = run.character.cameraCenter
        viewport = try XCTUnwrap(FixtureViewport(
            drawableWidth: 1600,
            drawableHeight: 1000,
            center: center,
            longEdgeCells: FixtureViewport.longEdgeCells,
            worldBounds: nil
        ))
        camera = LightingPass.projectionCamera(
            for: RenderCamera(
                position: SIMD2<Float>(Float(center.x), Float(center.y)),
                columns: viewport.columns,
                rows: viewport.rows,
                longEdgeCells: FixtureViewport.longEdgeCells
            ),
            viewport: viewport
        )
    }

    var packedLights: [GPULight] {
        LightingPass.packedLights(
            from: frame.lightSources, camera: camera, width: viewport.columns, height: viewport.rows
        )
    }

    var lightMasks: (attenuation: [LightAttenuationMask.Texel], glint: [LightGlintMask.Texel]) {
        LightingPass.lightMasks(snapshot: snapshot, viewport: viewport, camera: camera, residentChunks: nil)
    }

    var attenuationMask: [LightAttenuationMask.Texel] { lightMasks.attenuation }

    var glintMask: [LightGlintMask.Texel] { lightMasks.glint }

    func lightMap() -> [UInt8] {
        LightingPass.lightMap(lightSources: frame.lightSources, snapshot: snapshot, viewport: viewport, camera: camera)
    }
}

/// The plain and lava cave scenes and their CPU light maps, built once per test
/// process: cave generation and the full-frame light map dominate the cost of
/// the cave determinism, tile-list, and Metal parity tests. Each value is built
/// once by the thread-safe static initializer and never mutated, so sharing it
/// is safe.
struct SharedLightingCave {
    let scene: LightingCaveScene
    let lightMap: [UInt8]

    nonisolated(unsafe) static let plain = Result { () throws -> SharedLightingCave in
        let scene = try LightingCaveScene(withLavaBlock: false)
        return SharedLightingCave(scene: scene, lightMap: scene.lightMap())
    }

    nonisolated(unsafe) static let lava = Result { () throws -> SharedLightingCave in
        let scene = try LightingCaveScene(withLavaBlock: true)
        return SharedLightingCave(scene: scene, lightMap: scene.lightMap())
    }
}
