import Foundation
import XCTest
@testable import GamePresentation
import SimulationCore

/// Exact per-tile light lists: grid shape, buffer order, the box-overlap rule,
/// boundary cases, the memory bound, the Metal threadgroup rule, and byte-for-
/// byte equality of the CPU light map with and without culling.
final class LightTileListsTests: XCTestCase {
    // MARK: - Grid and order

    func testTileGridCoversNonMultipleViewport() {
        let lists = LightTileLists(lights: Self.seededLights(count: 400, seed: 0x7117, width: 509, height: 318),
                                   width: 509, height: 318)
        XCTAssertEqual(lists.tileColumns, 32)
        XCTAssertEqual(lists.tileRows, 20)
        XCTAssertEqual(lists.tileCount, 640)
        XCTAssertEqual(lists.offsets.count, 641)
        XCTAssertEqual(lists.offsets.first, 0)
        XCTAssertEqual(lists.offsets.last.map(Int.init), lists.lightIndices.count)
        XCTAssertEqual(lists.lightCount, 400)
        XCTAssertGreaterThan(lists.lightIndices.count, 0)
        for tile in 0..<lists.tileCount {
            XCTAssertLessThanOrEqual(lists.offsets[tile], lists.offsets[tile + 1], "offsets never decrease")
        }
    }

    func testTileListsAreStrictlyIncreasingInBufferOrder() {
        let lights = Self.seededLights(count: 400, seed: 0x7117, width: 509, height: 318)
        let lists = LightTileLists(lights: lights, width: 509, height: 318)
        XCTAssertEqual(lists, LightTileLists(lights: lights, width: 509, height: 318), "building is deterministic")
        for row in 0..<lists.tileRows {
            for column in 0..<lists.tileColumns {
                let list = Array(lists.lightIndices(inTileAtColumn: column, row: row))
                XCTAssertTrue(zip(list, list.dropFirst()).allSatisfy { $0 < $1 }, "tile (\(column),\(row))")
                XCTAssertTrue(list.allSatisfy { Int($0) < lights.count })
            }
        }
    }

    func testTileListsEqualBoxOverlap() {
        let width = 509
        let height = 318
        let lights = Self.seededLights(count: 400, seed: 0x7117, width: width, height: height)
        let lists = LightTileLists(lights: lights, width: width, height: height)
        let tileSize = LightTileLists.tileSize
        for row in 0..<lists.tileRows {
            for column in 0..<lists.tileColumns {
                let tileMinX = column * tileSize
                let tileMaxX = min(width, tileMinX + tileSize) - 1
                let tileMinY = row * tileSize
                let tileMaxY = min(height, tileMinY + tileSize) - 1
                let expected = lights.indices.filter { index in
                    guard let bounds = LightTileLists.texelBounds(of: lights[index], width: width, height: height) else {
                        return false
                    }
                    return bounds.minX <= tileMaxX && bounds.maxX >= tileMinX
                        && bounds.minY <= tileMaxY && bounds.maxY >= tileMinY
                }.map { UInt32($0) }
                XCTAssertEqual(Array(lists.lightIndices(inTileAtColumn: column, row: row)), expected,
                               "tile (\(column),\(row))")
            }
        }
    }

    /// Superset property: every light the kernel's distance test accepts at a
    /// texel is listed in that texel's tile.
    func testTileListsContainEveryLightInRangeOfEachTexel() {
        let width = 128
        let height = 72
        let lights = Self.seededLights(count: 400, seed: 0x7117, width: width, height: height)
        let lists = LightTileLists(lights: lights, width: width, height: height)
        var tileSets: [Set<UInt32>] = []
        for row in 0..<lists.tileRows {
            for column in 0..<lists.tileColumns {
                tileSets.append(Set(lists.lightIndices(inTileAtColumn: column, row: row)))
            }
        }
        var inRangePairs = 0
        for (index, light) in lights.enumerated() {
            let outerRadius = light.positionRadius.z * 2
            for y in 0..<height {
                for x in 0..<width {
                    let deltaX = Float(x) - light.positionRadius.x
                    let deltaY = Float(y) - light.positionRadius.y
                    guard deltaX * deltaX + deltaY * deltaY < outerRadius * outerRadius else { continue }
                    inRangePairs += 1
                    let tile = (y / LightTileLists.tileSize) * lists.tileColumns + x / LightTileLists.tileSize
                    if !tileSets[tile].contains(UInt32(index)) {
                        XCTFail("light \(index) reaches texel (\(x),\(y)) but tile \(tile) does not list it")
                        return
                    }
                }
            }
        }
        XCTAssertGreaterThan(inRangePairs, 10_000)
    }

    // MARK: - Boundaries

    func testLightOnTileEdge() {
        // Radius 1: the box is p - 2 ... p + 2.
        let cases: [(position: Float, tiles: [Int])] = [(16, [0, 1]), (18, [1]), (13, [0])]
        for (position, tiles) in cases {
            let horizontal = LightTileLists(lights: [Self.light(x: position, y: 40, radius: 1)], width: 64, height: 64)
            let vertical = LightTileLists(lights: [Self.light(x: 40, y: position, radius: 1)], width: 64, height: 64)
            for tile in 0..<4 {
                let listed: [UInt32] = tiles.contains(tile) ? [0] : []
                XCTAssertEqual(Array(horizontal.lightIndices(inTileAtColumn: tile, row: 2)), listed,
                               "x \(position) column \(tile)")
                XCTAssertEqual(Array(vertical.lightIndices(inTileAtColumn: 2, row: tile)), listed,
                               "y \(position) row \(tile)")
            }
            XCTAssertEqual(horizontal.lightIndices.count, tiles.count)
            XCTAssertEqual(vertical.lightIndices.count, tiles.count)
        }
    }

    func testPartlyOffGridLightIsClampedToTheGrid() {
        let light = Self.light(x: -5, y: -5, radius: 4)
        XCTAssertEqual(
            LightTileLists.texelBounds(of: light, width: 64, height: 64),
            LightTileLists.TexelBounds(minX: 0, maxX: 3, minY: 0, maxY: 3)
        )
        let lists = LightTileLists(lights: [light], width: 64, height: 64)
        XCTAssertEqual(Array(lists.lightIndices(inTileAtColumn: 0, row: 0)), [0])
        XCTAssertEqual(lists.lightIndices, [0], "only tile (0,0) lists the light")
    }

    func testEntirelyOffGridLightHasNoEntries() {
        let width = 64
        let height = 48
        let offGrid = [
            Self.light(x: -30, y: 20, radius: 6),
            Self.light(x: 20, y: Float(height + 30), radius: 6)
        ]
        for light in offGrid {
            XCTAssertNil(LightTileLists.texelBounds(of: light, width: width, height: height))
        }
        let lists = LightTileLists(lights: offGrid, width: width, height: height)
        XCTAssertEqual(lists.lightCount, 2)
        XCTAssertTrue(lists.lightIndices.isEmpty)
        XCTAssertEqual(lists.offsets, [UInt32](repeating: 0, count: lists.tileCount + 1))
    }

    func testDiagonalRadiusLightIsListedInEveryTile() throws {
        let viewport = try XCTUnwrap(FixtureViewport(
            drawableWidth: 1280,
            drawableHeight: 720,
            center: CellPosition(x: 0, y: 0),
            longEdgeCells: 128
        ))
        let source = RenderLightSource(
            id: 1,
            type: .point,
            position: CellPosition(x: -60, y: 30),
            color: SIMD3<Float>(1, 1, 1),
            radius: 1e6,
            castsOcclusion: true,
            intensity: 1,
            shadowSoftness: 1.5
        )
        let lights = LightingPass.packedLights(
            from: [source],
            camera: LightingPass.projectionCamera(for: nil, viewport: viewport),
            width: viewport.columns,
            height: viewport.rows
        )
        XCTAssertEqual(lights.count, 1)
        XCTAssertEqual(lights.first?.positionRadius.z, hypot(Float(viewport.columns), Float(viewport.rows)))
        let lists = LightTileLists(lights: lights, width: viewport.columns, height: viewport.rows)
        XCTAssertEqual(lists.tileCount, 8 * 5)
        for row in 0..<lists.tileRows {
            for column in 0..<lists.tileColumns {
                XCTAssertEqual(Array(lists.lightIndices(inTileAtColumn: column, row: row)), [0])
            }
        }
    }

    func testZeroLightsBuildEmptyLists() {
        let lists = LightTileLists(lights: [], width: 509, height: 318)
        XCTAssertEqual(lists.lightCount, 0)
        XCTAssertEqual(lists.offsets, [UInt32](repeating: 0, count: 641))
        XCTAssertTrue(lists.lightIndices.isEmpty)

        let empty = LightTileLists(lights: [Self.light(x: 0, y: 0, radius: 4)], width: 0, height: 0)
        XCTAssertEqual(empty.tileCount, 0)
        XCTAssertEqual(empty.offsets, [0])
        XCTAssertTrue(empty.lightIndices.isEmpty)
        XCTAssertEqual(
            LightingPass.lightMap(packedLights: [], attenuationMask: [], glintMask: [], width: 0, height: 0),
            []
        )
        XCTAssertEqual(
            LightingPass.lightMap(
                packedLights: [],
                attenuationMask: [LightAttenuationMask.Texel](repeating: .zero, count: 40 * 20),
                glintMask: LightGlintMask.empty(width: 40, height: 20),
                width: 40,
                height: 20
            ),
            [UInt8](repeating: 0, count: 40 * 20 * 4)
        )
    }

    func testEveryLightInEveryTileListsAllLights() {
        let lists = LightTileLists.everyLightInEveryTile(lightCount: 5, width: 40, height: 20)
        XCTAssertEqual(lists.tileColumns, 3)
        XCTAssertEqual(lists.tileRows, 2)
        XCTAssertEqual(lists.lightCount, 5)
        XCTAssertEqual(lists.offsets, [0, 5, 10, 15, 20, 25, 30])
        for row in 0..<2 {
            for column in 0..<3 {
                XCTAssertEqual(Array(lists.lightIndices(inTileAtColumn: column, row: row)), [0, 1, 2, 3, 4])
            }
        }
    }

    /// Builder only: dispatching lists this long is not tested on the GPU.
    func testManyLargeLightsStayWithinTheEntryBound() {
        let width = 509
        let height = 318
        let diagonal = hypot(Float(width), Float(height))
        var random = SplitMix64(seed: 0xB16_7117)
        let diagonalLights = (0..<2_048).map { _ in
            Self.light(
                x: Float(Int(random.next() % UInt64(width))),
                y: Float(Int(random.next() % UInt64(height))),
                radius: diagonal
            )
        }
        let lists = LightTileLists(lights: diagonalLights, width: width, height: height)
        XCTAssertEqual(lists.lightIndices.count, 1_310_720)
        XCTAssertEqual(lists.lightIndices.count, diagonalLights.count * lists.tileCount)
        let allLights = (0..<UInt32(2_048)).map { $0 }
        for row in 0..<lists.tileRows {
            for column in 0..<lists.tileColumns {
                XCTAssertEqual(Array(lists.lightIndices(inTileAtColumn: column, row: row)), allLights)
            }
        }

        let mixed = Self.seededLights(count: 400, seed: 0x7117, width: width, height: height)
        let mixedLists = LightTileLists(lights: mixed, width: width, height: height)
        let expectedEntries = mixed.reduce(0) { total, light in
            guard let bounds = LightTileLists.texelBounds(of: light, width: width, height: height) else {
                return total
            }
            let tileSize = LightTileLists.tileSize
            let columns = bounds.maxX / tileSize - bounds.minX / tileSize + 1
            let rows = bounds.maxY / tileSize - bounds.minY / tileSize + 1
            return total + columns * rows
        }
        XCTAssertEqual(mixedLists.lightIndices.count, expectedEntries)
        XCTAssertLessThanOrEqual(mixedLists.lightIndices.count, mixed.count * mixedLists.tileCount)
    }

    func testThreadgroupNestsInOneTile() {
        let cases: [(maxThreads: Int, size: (width: Int, height: Int)?)] = [
            (1024, (16, 16)), (512, (16, 16)), (256, (16, 16)),
            (192, (16, 8)), (128, (16, 8)), (64, (16, 4)),
            (32, (16, 2)), (16, (16, 1)), (8, nil)
        ]
        for (maxThreads, expected) in cases {
            let size = LightingShaderSource.threadgroupSize(maxTotalThreadsPerThreadgroup: maxThreads)
            XCTAssertEqual(size?.width, expected?.width, "max \(maxThreads)")
            XCTAssertEqual(size?.height, expected?.height, "max \(maxThreads)")
            if let size {
                XCTAssertEqual(LightTileLists.tileSize % size.height, 0, "height divides the tile")
                XCTAssertEqual(size.width, LightTileLists.tileSize)
            }
        }
    }

    // MARK: - CPU light map: culled equals unculled

    func testCulledLightMapMatchesUnculledFixture() throws {
        let fixture = try LightingFixtureScene()
        try assertCulledLightMapMatchesUnculled(
            name: "fixture",
            lights: fixture.packedLights,
            mask: fixture.attenuationMask,
            glint: fixture.glintMask,
            width: fixture.width,
            height: fixture.height,
            endToEnd: nil
        )
    }

    func testCulledLightMapMatchesUnculledCave() throws {
        let cave = try SharedLightingCave.plain.get()
        XCTAssertEqual(cave.scene.packedLights.count, 17)
        try assertCulledLightMapMatchesUnculled(
            name: "cave",
            lights: cave.scene.packedLights,
            mask: cave.scene.attenuationMask,
            glint: cave.scene.glintMask,
            width: cave.scene.viewport.columns,
            height: cave.scene.viewport.rows,
            endToEnd: cave.lightMap
        )
    }

    func testCulledLightMapMatchesUnculledLava() throws {
        let lava = try SharedLightingCave.lava.get()
        XCTAssertEqual(lava.scene.packedLights.count, 2_897)
        try assertCulledLightMapMatchesUnculled(
            name: "lava",
            lights: lava.scene.packedLights,
            mask: lava.scene.attenuationMask,
            glint: lava.scene.glintMask,
            width: lava.scene.viewport.columns,
            height: lava.scene.viewport.rows,
            endToEnd: lava.lightMap
        )
    }

    /// 200 seeded lights around the 128 x 72 fixture, many partly or entirely
    /// off the grid, with fractional radii. The low intensity keeps most sums
    /// below 1, so the bytes compare unclamped light.
    func testCulledLightMapMatchesUnculledSeededLights() throws {
        let fixture = try LightingFixtureScene()
        let lights = Self.seededLights(
            count: 200,
            seed: 0x5EED_7117,
            width: fixture.width,
            height: fixture.height,
            intensity: 0.02
        )
        XCTAssertTrue(lights.contains { $0.positionRadius.x < 0 }, "some lights sit left of the grid")
        XCTAssertTrue(
            lights.contains { LightTileLists.texelBounds(of: $0, width: fixture.width, height: fixture.height) == nil },
            "some lights are entirely off the grid"
        )
        try assertCulledLightMapMatchesUnculled(
            name: "seeded",
            lights: lights,
            mask: fixture.attenuationMask,
            glint: fixture.glintMask,
            width: fixture.width,
            height: fixture.height,
            endToEnd: nil
        )
    }

    // MARK: - Helpers

    /// Tile lists, every light in every tile, the public entry point, and the
    /// serial reference produce the same bytes.
    private func assertCulledLightMapMatchesUnculled(
        name: String,
        lights: [GPULight],
        mask: [LightAttenuationMask.Texel],
        glint: [LightGlintMask.Texel],
        width: Int,
        height: Int,
        endToEnd: [UInt8]?
    ) throws {
        let culled = LightingPass.lightMap(
            packedLights: lights,
            tileLists: LightTileLists(lights: lights, width: width, height: height),
            attenuationMask: mask,
            glintMask: glint,
            width: width,
            height: height
        )
        let unculled = LightingPass.lightMap(
            packedLights: lights,
            tileLists: .everyLightInEveryTile(lightCount: lights.count, width: width, height: height),
            attenuationMask: mask,
            glintMask: glint,
            width: width,
            height: height
        )
        let publicMap = LightingPass.lightMap(
            packedLights: lights, attenuationMask: mask, glintMask: glint, width: width, height: height
        )
        let serial = LightingFixtureScene.serialReferenceLightMap(
            lights: lights, mask: mask, glint: glint, width: width, height: height
        )
        let litTexels = stride(from: 3, to: culled.count, by: 4).filter { culled[$0] > 0 }.count
        XCTAssertGreaterThan(litTexels, 1000, "\(name) is lit")
        Self.assertBytesEqual(culled, unculled, "\(name): tile lists against every light in every tile")
        Self.assertBytesEqual(culled, publicMap, "\(name): tile lists against the public entry point")
        Self.assertBytesEqual(culled, serial, "\(name): tile lists against the serial reference")
        if let endToEnd {
            Self.assertBytesEqual(culled, endToEnd, "\(name): tile lists against the light-source entry point")
        }
    }

    /// Reports the number of differing bytes and the first one instead of
    /// printing two full light maps.
    private static func assertBytesEqual(
        _ actual: [UInt8],
        _ expected: [UInt8],
        _ message: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(actual.count, expected.count, message, file: file, line: line)
        let differing = zip(actual, expected).enumerated().filter { $0.element.0 != $0.element.1 }
        if let first = differing.first {
            XCTFail(
                "\(message): \(differing.count) bytes differ, first at byte \(first.offset)"
                    + " (\(first.element.0) against \(first.element.1))",
                file: file,
                line: line
            )
        }
    }

    private static func light(x: Float, y: Float, radius: Float) -> GPULight {
        GPULight(
            positionRadius: SIMD4<Float>(x, y, radius, 1),
            colorIntensity: SIMD4<Float>(1, 1, 1, 0.5),
            shadowSoftness: 0
        )
    }

    /// Integer positions from 80 texels left of / above the grid to 80 past it
    /// (some partly, some entirely off the grid), fractional radius 0.3-60,
    /// softness 0-radius, alternating occlusion.
    static func seededLights(
        count: Int,
        seed: UInt64,
        width: Int,
        height: Int,
        intensity: Float = 0.3
    ) -> [GPULight] {
        var random = SplitMix64(seed: seed)
        var lights: [GPULight] = []
        for index in 0..<count {
            let x = Float(Int(random.next() % UInt64(width + 160)) - 80)
            let y = Float(Int(random.next() % UInt64(height + 160)) - 80)
            let radius = 0.3 + Float(random.next() % 59_701) / 1000
            let softness = radius * Float(random.next() % 1001) / 1000
            lights.append(GPULight(
                positionRadius: SIMD4<Float>(x, y, radius, index % 2 == 0 ? 1 : 0),
                colorIntensity: SIMD4<Float>(0.8, 0.6, 0.4, intensity),
                shadowSoftness: softness
            ))
        }
        return lights
    }
}
