import XCTest
@testable import GamePresentation
@testable import SimulationCore

/// The self-light floor (`LightingPass.selfLightFloor`): every emitting cell's
/// light-map texel reaches the floor in each channel whatever the light list
/// holds, and no other texel changes. CPU only; `LightingMetalTests` holds the
/// kernel parity.
final class LightSelfFloorTests: XCTestCase {
    /// The floor as a light-map byte.
    private static let floorByte = UInt8((LightingPass.selfLightFloor * 255).rounded(.toNearestOrEven))

    func testFloorRoundsToByte128() throws {
        XCTAssertEqual(LightingPass.selfLightFloor, 0.5)
        XCTAssertEqual(Self.floorByte, 128)
        let fire = CellPosition(x: 0, y: 0)
        let snapshot = try Self.snapshot([(fire, .fire)])
        let viewport = try EmitterLightReductionTests.viewport(center: CellPosition(x: 0, y: 0))
        let map = Self.lightMap(snapshot, viewport: viewport, lights: [])
        XCTAssertEqual(Self.pixel(map, viewport: viewport, at: fire), [128, 128, 128, 255])
    }

    /// A lone fire cell composited at the shipping ambient keeps at least
    /// `ambient + floor` of its unlit colour; without the floor its own light
    /// leaves it far darker.
    func testLoneFireCompositeMeetsFloor() throws {
        let fire = CellPosition(x: 0, y: 0)
        let snapshot = try Self.snapshot([(fire, .fire)])
        let viewport = try EmitterLightReductionTests.viewport(center: CellPosition(x: 0, y: 0))
        let ambient: Float = 0.15
        let unlit = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, frame: 0).pixels
        let lights = LightingPass.fixtureLightSources(snapshot: snapshot, viewport: viewport, character: nil)
        XCTAssertEqual(lights.count, 1)
        func composite(selfLightFloor: Float) -> [UInt8] {
            var pixels = unlit
            FixturePixels.applyLightMap(
                to: &pixels,
                lightMap: Self.lightMap(snapshot, viewport: viewport, lights: lights, selfLightFloor: selfLightFloor),
                width: viewport.columns,
                height: viewport.rows,
                ambient: ambient
            )
            return pixels
        }
        let lit = composite(selfLightFloor: LightingPass.selfLightFloor)
        let unfloored = composite(selfLightFloor: 0)
        let offset = Self.texel(viewport, at: fire) * 4
        let bound = { (channel: Int) in Float(unlit[offset + channel]) * (ambient + LightingPass.selfLightFloor) - 2 }
        XCTAssertGreaterThan(unlit[offset], 0, "the fire cell is drawn")
        for channel in 0..<3 {
            XCTAssertGreaterThanOrEqual(Float(lit[offset + channel]), bound(channel), "channel \(channel)")
        }
        XCTAssertTrue(
            (0..<3).contains { Float(unfloored[offset + $0]) < bound($0) },
            "the fire's own light alone already meets the floor, so this test shows nothing"
        )
    }

    /// One cell of every material, cold and burning: with no light at all only
    /// the emitting cells are lit, at exactly the floor; under a bright tinted
    /// light the emitting cells take the per-channel maximum of light and floor
    /// and every other texel is byte-identical to the map without the floor.
    func testFloorAppliesToExactlyEmittingCells() throws {
        var cells: [(CellPosition, Material)] = []
        var burningCells: [CellPosition] = []
        var emitting: [CellPosition] = []
        // Track which cells should receive the self-light floor (historically: fire,
        /// lava, magicLiquid in both states; pitch and oil burning only).
        var floorCells: Set<CellPosition> = []
        for (index, material) in Material.allCases.filter({ $0 != .empty }).enumerated() {
            for burning in [false, true] {
                let cell = CellPosition(x: -60 + 3 * index, y: burning ? -3 : 3)
                cells.append((cell, material))
                if burning {
                    burningCells.append(cell)
                }
                let isEmitting = FixturePixels.emissiveLight(material: material, isBurning: burning) != nil
                if isEmitting {
                    emitting.append(cell)
                }
                // Floor applies to fire, lava, magicLiquid in both states; pitch, oil, coal, wood burning only.
                let getsFloor: Bool
                switch (material, burning) {
                case (.fire, _), (.lava, _), (.magicLiquid, _):
                    getsFloor = true
                case (.pitch, true), (.oil, true), (.coal, true), (.wood, true):
                    getsFloor = true
                default:
                    getsFloor = false
                }
                if getsFloor {
                    floorCells.insert(cell)
                }
            }
        }
        XCTAssertLessThan(cells.last?.0.x ?? .max, 64, "every cell inside the viewport")
        // Fire, lava and magic liquid in both states; pitch, oil, coal, and wood burning only.
        XCTAssertEqual(emitting.count, 10)
        // Floor applies to fire/lava/magicLiquid (both states) + pitch/oil/coal/wood (burning).
        XCTAssertEqual(floorCells.count, 10)
        let snapshot = try Self.snapshot(cells, burning: burningCells)
        let viewport = try EmitterLightReductionTests.viewport(center: CellPosition(x: 0, y: 0))
        let emitterTexels = Set(emitting.map { Self.texel(viewport, at: $0) })
        let floorTexels = Set(floorCells.map { Self.texel(viewport, at: $0) })
        let pixelCount = viewport.columns * viewport.rows

        let dark = Self.lightMap(snapshot, viewport: viewport, lights: [])
        for index in 0..<pixelCount {
            let hasFloor = floorTexels.contains(index)
            let expected: [UInt8] = hasFloor ? [Self.floorByte, Self.floorByte, Self.floorByte, 255] : [0, 0, 0, 0]
            XCTAssertEqual(Array(dark[index * 4..<index * 4 + 4]), expected, "texel \(index)")
        }

        let light = RenderLightSource(
            id: 1, type: .point, position: try XCTUnwrap(emitting.first), color: SIMD3<Float>(0.2, 0.4, 1.0),
            radius: 100, castsOcclusion: false, intensity: 1, shadowSoftness: 0
        )
        let floored = Self.lightMap(snapshot, viewport: viewport, lights: [light])
        let unfloored = Self.lightMap(snapshot, viewport: viewport, lights: [light], selfLightFloor: 0)
        var aboveFloor = 0
        for index in 0..<pixelCount {
            let texel = Array(floored[index * 4..<index * 4 + 4])
            let plain = Array(unfloored[index * 4..<index * 4 + 4])
            guard emitterTexels.contains(index) else {
                XCTAssertEqual(texel, plain, "non-emitter texel \(index)")
                continue
            }
            let hasFloor = floorTexels.contains(index)
            if hasFloor {
                XCTAssertEqual(texel, plain.prefix(3).map { max($0, Self.floorByte) } + [255], "emitter texel \(index)")
                aboveFloor += texel.prefix(3).filter { $0 > Self.floorByte }.count
            } else {
                // Emitters without floor (coal, wood burning) get no floor
                XCTAssertEqual(texel, plain, "emitter texel without floor \(index)")
            }
        }
        XCTAssertGreaterThan(aboveFloor, 0, "the light must raise some emitter channel above the floor")
    }

    /// A scene without emitting cells carries no floor flag, and its light map
    /// is byte-identical to the map without the floor.
    func testSceneWithoutEmittersIsUnchanged() throws {
        let scene = try LightingFixtureScene()
        XCTAssertTrue(scene.glintMask.allSatisfy { $0.w == 0 || $0.w == 1 })
        XCTAssertTrue(scene.glintMask.contains { $0.w == 1 }, "the fixture's water pool glints")
        func map(selfLightFloor: Float) -> [UInt8] {
            LightingPass.lightMap(
                packedLights: scene.packedLights,
                tileLists: LightTileLists(lights: scene.packedLights, width: scene.width, height: scene.height),
                attenuationMask: scene.attenuationMask,
                glintMask: scene.glintMask,
                width: scene.width,
                height: scene.height,
                selfLightFloor: selfLightFloor
            )
        }
        XCTAssertEqual(map(selfLightFloor: LightingPass.selfLightFloor), map(selfLightFloor: 0))
    }

    /// The floor comes from the snapshot: block-merged, rim-only, and empty
    /// light lists all leave every emitting cell's texel at or above it.
    func testFloorDoesNotNeedTheLightList() throws {
        for (name, shared) in [("cave", SharedLightingCave.plain), ("lava", SharedLightingCave.lava)] {
            let scene = try shared.get().scene
            let width = scene.viewport.columns
            let height = scene.viewport.rows
            let sources = scene.frame.lightSources
            let masks = scene.lightMasks
            let emitterTexels = EmitterLightReduction.emitterTexels(
                of: sources, camera: scene.camera, width: width, height: height
            )
            XCTAssertGreaterThanOrEqual(emitterTexels.count, name == "lava" ? 2_880 : 1, name)
            let lists: [(String, [RenderLightSource])] = [
                ("block4", EmitterLightReduction.block4.reduce(sources)),
                ("rimDark", EmitterLightReduction.rimDark.reduce(sources)),
                ("empty", [])
            ]
            for (label, lights) in lists {
                let packed = LightingPass.packedLights(
                    from: lights, camera: scene.camera, width: width, height: height
                )
                let map = LightingPass.lightMap(
                    packedLights: packed,
                    attenuationMask: masks.attenuation,
                    glintMask: masks.glint,
                    width: width,
                    height: height
                )
                let belowFloor = emitterTexels.filter { index in
                    map[index * 4 + 3] != 255 || (0..<3).contains { map[index * 4 + $0] < Self.floorByte }
                }
                XCTAssertEqual(belowFloor, [], "\(name) \(label)")
            }
        }
    }

    /// Border texels are floored; a cell in a chunk outside the residency mask
    /// is unknown and is not; cold pitch is not, burning pitch is; negative
    /// world coordinates map like any others.
    func testFloorEdges() throws {
        let center = CellPosition(x: 0, y: 0)
        let viewport = try EmitterLightReductionTests.viewport(center: center)
        // Viewport cells: x -64...63, y -36...35.
        let border = [
            CellPosition(x: -64, y: 35), CellPosition(x: 63, y: 35), CellPosition(x: -64, y: -36),
            CellPosition(x: 63, y: -36), CellPosition(x: 0, y: 35), CellPosition(x: -64, y: 0)
        ]
        let resident = CellPosition(x: -20, y: -30)
        let nonResident = CellPosition(x: 40, y: 20)
        XCTAssertNotEqual(ChunkPosition(cell: resident), ChunkPosition(cell: nonResident))
        let coldPitch = CellPosition(x: 10, y: 0)
        let burningPitch = CellPosition(x: 13, y: 0)
        let snapshot = try Self.snapshot(
            border.map { ($0, .fire) } + [
                (resident, .lava), (nonResident, .lava), (coldPitch, .pitch), (burningPitch, .pitch)
            ],
            burning: [burningPitch]
        )
        let floored: [UInt8] = [128, 128, 128, 255]
        let dark: [UInt8] = [0, 0, 0, 0]

        let map = Self.lightMap(snapshot, viewport: viewport, lights: [])
        for cell in border + [resident, nonResident, burningPitch] {
            XCTAssertEqual(Self.pixel(map, viewport: viewport, at: cell), floored, "\(cell)")
        }
        XCTAssertEqual(Self.pixel(map, viewport: viewport, at: coldPitch), dark, "cold pitch")

        let residentOnly = Self.lightMap(
            snapshot, viewport: viewport, lights: [], residentChunks: [ChunkPosition(cell: resident)]
        )
        XCTAssertEqual(Self.pixel(residentOnly, viewport: viewport, at: resident), floored, "resident")
        XCTAssertEqual(Self.pixel(residentOnly, viewport: viewport, at: nonResident), dark, "not resident")

        let negativeCenter = CellPosition(x: -300, y: -200)
        let negativeViewport = try EmitterLightReductionTests.viewport(center: negativeCenter)
        let negativeFire = CellPosition(x: -310, y: -205)
        let negativeBurningPitch = CellPosition(x: -290, y: -195)
        let negativeColdPitch = CellPosition(x: -300, y: -190)
        let negativeSnapshot = try Self.snapshot(
            [(negativeFire, .fire), (negativeBurningPitch, .pitch), (negativeColdPitch, .pitch)],
            burning: [negativeBurningPitch]
        )
        let negativeMap = Self.lightMap(negativeSnapshot, viewport: negativeViewport, lights: [])
        let negativeTexels = Set([negativeFire, negativeBurningPitch].map { Self.texel(negativeViewport, at: $0) })
        for index in 0..<(negativeViewport.columns * negativeViewport.rows) {
            let expected = negativeTexels.contains(index) ? floored : dark
            XCTAssertEqual(Array(negativeMap[index * 4..<index * 4 + 4]), expected, "negative texel \(index)")
        }
    }

    // MARK: - Helpers

    /// A still snapshot of `cells` (physics runs far away), with `burning`
    /// cells set burning and every other cell cold.
    static func snapshot(
        _ cells: [(CellPosition, Material)],
        burning: [CellPosition] = []
    ) throws -> SimulationSnapshot {
        var simulation = Simulation(seed: 817)
        var remaining = cells[...]
        repeat {
            let batch = remaining.prefix(Simulation.maxSpellCommandsPerTick)
            remaining = remaining.dropFirst(batch.count)
            let tick = simulation.snapshot.tick + 1
            for (position, material) in batch {
                try simulation.enqueue(.init(tick: tick, position: position, material: material))
            }
            try simulation.advance(activeChunks: ChunkRegion(x: 1000...1000, y: 1000...1000))
        } while !remaining.isEmpty
        let burningSet = Set(burning)
        for (position, _) in cells {
            let isBurning = burningSet.contains(position)
            try simulation.setThermalState(.init(heat: isBurning ? 100 : 0, isBurning: isBurning), at: position)
        }
        return simulation.snapshot
    }

    /// The CPU light map of `lights` over the snapshot's masks.
    static func lightMap(
        _ snapshot: SimulationSnapshot,
        viewport: FixtureViewport,
        lights: [RenderLightSource],
        residentChunks: Set<ChunkPosition>? = nil,
        selfLightFloor: Float = LightingPass.selfLightFloor
    ) -> [UInt8] {
        let width = viewport.columns
        let height = viewport.rows
        let masks = LightingPass.lightMasks(snapshot: snapshot, viewport: viewport, residentChunks: residentChunks)
        let packed = LightingPass.packedLights(
            from: lights,
            camera: LightingPass.projectionCamera(for: nil, viewport: viewport),
            width: width,
            height: height
        )
        return LightingPass.lightMap(
            packedLights: packed,
            tileLists: LightTileLists(lights: packed, width: width, height: height),
            attenuationMask: masks.attenuation,
            glintMask: masks.glint,
            width: width,
            height: height,
            selfLightFloor: selfLightFloor
        )
    }

    /// Light-map texel index of a world cell (row 0 = top viewport row).
    static func texel(_ viewport: FixtureViewport, at cell: CellPosition) -> Int {
        (viewport.rows / 2 - 1 - (cell.y - viewport.center.y)) * viewport.columns
            + cell.x - viewport.center.x + viewport.columns / 2
    }

    private static func pixel(_ map: [UInt8], viewport: FixtureViewport, at cell: CellPosition) -> [UInt8] {
        let offset = texel(viewport, at: cell) * 4
        return Array(map[offset..<offset + 4])
    }
}
