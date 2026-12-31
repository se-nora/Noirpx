import WorldTestSupport
import XCTest
@testable import SimulationCore

/// The streamed-world generator is a pure function of (seed, cell): generation
/// order, neighbors and rectangle boundaries never change a cell.
final class StreamedWorldGenerationTests: XCTestCase {
    private let seed: UInt64 = DailyWorld.seed
    private let generationChunkWidth = 512

    private func digest(_ cells: [Material]) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for material in cells {
            hash ^= UInt64(material.rawValue)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }

    private func generationRect(gx: Int, gy: Int, width: Int = 1, height: Int = 1) -> CellRect {
        CellRect(minX: gx * generationChunkWidth, minY: gy * generationChunkWidth,
                 maxX: (gx + width) * generationChunkWidth - 1, maxY: (gy + height) * generationChunkWidth - 1)
    }

    // MARK: - Criterion 1: generation order

    /// Generates the in-world neighbors of (gx, gy) first, in 8 seeded visit
    /// orders, each on a fresh generator, then the target chunk; every result
    /// equals the directly generated chunk.
    private func assertDirectEqualsAfterNeighbors(gx: Int, gy: Int,
                                                  file: StaticString = #filePath, line: UInt = #line) {
        let direct = StreamedWorldGenerator(seed: seed).generationChunkCells(gx: gx, gy: gy)
        XCTAssertEqual(direct.count, generationChunkWidth * generationChunkWidth, file: file, line: line)
        var neighbors: [(Int, Int)] = []
        for dy in -1...1 {
            for dx in -1...1 where !(dx == 0 && dy == 0) {
                let x = gx + dx
                let y = gy + dy
                if (0...31).contains(x) && (-64 ... -1).contains(y) { neighbors.append((x, y)) }
            }
        }
        for order in 0..<8 {
            var shuffler = DeterministicShuffler(seed: 0xA11CE + UInt64(order))
            var visit = neighbors
            visit.shuffle(using: &shuffler)
            let generator = StreamedWorldGenerator(seed: seed)
            for (x, y) in visit {
                _ = generator.generationChunkCells(gx: x, gy: y)
            }
            let after = generator.generationChunkCells(gx: gx, gy: gy)
            XCTAssertTrue(after == direct, "order \(order) changed chunk (\(gx), \(gy))", file: file, line: line)
            XCTAssertEqual(digest(after), digest(direct), file: file, line: line)
        }
    }

    func testDirectEqualsAfterNeighbors_TopLeftCorner() {
        assertDirectEqualsAfterNeighbors(gx: 0, gy: -1)
    }

    func testDirectEqualsAfterNeighbors_TopRightCorner() {
        assertDirectEqualsAfterNeighbors(gx: 31, gy: -1)
    }

    func testDirectEqualsAfterNeighbors_BottomLeftCorner() {
        assertDirectEqualsAfterNeighbors(gx: 0, gy: -64)
    }

    func testDirectEqualsAfterNeighbors_BottomRightCorner() {
        assertDirectEqualsAfterNeighbors(gx: 31, gy: -64)
    }

    func testDirectEqualsAfterNeighbors_Interior() {
        assertDirectEqualsAfterNeighbors(gx: 16, gy: -32)
    }

    /// gy = -9 spans depth 4,096...4,607, which holds the band 0/1 boundary.
    func testDirectEqualsAfterNeighbors_DepthBandBoundary() {
        let generator = StreamedWorldGenerator(seed: seed)
        let bands = Set(stride(from: 4_096, through: 4_607, by: 8).map { generator.band(atX: 16 * 512 + 100, depth: $0) })
        XCTAssertEqual(bands, [0, 1], "gy = -9 must straddle the first band boundary")
        assertDirectEqualsAfterNeighbors(gx: 16, gy: -9)
    }

    // MARK: - Criterion 2: seams

    /// A 2 × 2 window generated as one rectangle equals the assembly of its
    /// four independently generated generation chunks.
    private func assertWindowEqualsAssembly(gx: Int, gy: Int, file: StaticString = #filePath, line: UInt = #line) {
        let generator = StreamedWorldGenerator(seed: seed)
        let window = generator.materials(in: generationRect(gx: gx, gy: gy, width: 2, height: 2))
        let width = 2 * generationChunkWidth
        var assembled = [Material](repeating: .empty, count: width * width)
        for blockY in 0..<2 {
            for blockX in 0..<2 {
                let cells = generator.generationChunkCells(gx: gx + blockX, gy: gy + blockY)
                for row in 0..<generationChunkWidth {
                    let source = row * generationChunkWidth
                    let destination = (blockY * generationChunkWidth + row) * width + blockX * generationChunkWidth
                    assembled.replaceSubrange(destination..<(destination + generationChunkWidth),
                                              with: cells[source..<(source + generationChunkWidth)])
                }
            }
        }
        XCTAssertTrue(window == assembled, "2x2 window at (\(gx), \(gy)) has a seam", file: file, line: line)
        XCTAssertEqual(digest(window), digest(assembled), file: file, line: line)
    }

    func testTwoByTwoWindowEqualsAssembledGenerationChunks() {
        // World-edge block: top-left corner of the world.
        assertWindowEqualsAssembly(gx: 0, gy: -2)
        // Interior block across the band 3/4 boundary (depth 16,384...17,407).
        let generator = StreamedWorldGenerator(seed: seed)
        let bands = Set(stride(from: 16_384, through: 17_407, by: 16).map { generator.band(atX: 10 * 512, depth: $0) })
        XCTAssertEqual(bands, [3, 4])
        assertWindowEqualsAssembly(gx: 10, gy: -34)
    }

    func testRectGenerationMatchesPerCellReference() {
        let generator = StreamedWorldGenerator(seed: seed)
        var shuffler = DeterministicShuffler(seed: 0x5EED)
        var compared = 0
        var materials: Set<Material> = []
        // 64 seeded 8 × 8 rectangles anywhere in (and just outside) the world.
        for _ in 0..<64 {
            let minX = Int(shuffler.next() % 16_400) - 8
            let minY = -Int(shuffler.next() % 32_784)
            let rect = CellRect(minX: minX, minY: minY, maxX: minX + 7, maxY: minY + 7)
            let cells = generator.materials(in: rect)
            for row in 0..<8 {
                for column in 0..<8 {
                    let expected = generator.material(at: CellPosition(x: minX + column, y: minY + row))
                    XCTAssertEqual(cells[row * 8 + column], expected)
                    materials.insert(expected)
                    compared += 1
                }
            }
        }
        XCTAssertEqual(compared, 4_096)
        // One full pocket-bearing simulation chunk in each band, cell for cell.
        for band in 0..<StreamedWorldGenerator.bandCount {
            guard let content = firstChunkWithPocket(generator, band: band) else {
                return XCTFail("no pocket chunk found in band \(band)")
            }
            for (index, material) in content.cells.enumerated() {
                let cell = CellPosition(x: content.position.x * 64 + index % 64,
                                        y: content.position.y * 64 + index / 64)
                XCTAssertEqual(material, generator.material(at: cell))
                materials.insert(material)
            }
        }
        XCTAssertGreaterThanOrEqual(materials.subtracting([.empty, .solid]).count, 3,
                                    "the comparison must cover pocket materials")
    }

    /// The first simulation chunk, in row then column order from depth
    /// `bandSpacing * band + 1_024` down 48 chunk rows (all inside band
    /// `band`), that holds a pocket cell, or `containing` when given.
    private func firstChunkWithPocket(_ generator: StreamedWorldGenerator, band: Int,
                                      containing: Material? = nil) -> ChunkSnapshot? {
        let firstChunkRow = -1 - (StreamedWorldGenerator.bandSpacing * band + 1_024) / 64
        for row in 0..<48 {
            for column in 0..<64 {
                let content = generator.simulationChunkContent(at: ChunkPosition(x: 40 + column, y: firstChunkRow - row))
                let found = content.cells.contains { material in
                    containing.map { material == $0 } ?? (material != .empty && material != .solid)
                }
                if found { return content }
            }
        }
        return nil
    }

    func testDifferentSeedsProduceDifferentDigests() {
        let rect = generationRect(gx: 16, gy: -32)
        let first = StreamedWorldGenerator(seed: seed).materials(in: rect)
        let second = StreamedWorldGenerator(seed: seed &+ 1).materials(in: rect)
        XCTAssertNotEqual(digest(first), digest(second))
        XCTAssertEqual(digest(first), digest(StreamedWorldGenerator(seed: seed).materials(in: rect)))
    }

    // MARK: - Criterion 3: navigability

    private func assertFootprintEmpty(_ generator: StreamedWorldGenerator, origin: CellPosition,
                                      _ message: @autoclosure () -> String,
                                      file: StaticString = #filePath, line: UInt = #line) -> Bool {
        for dy in 0..<FixtureCharacter.height {
            for dx in 0..<FixtureCharacter.width {
                let cell = CellPosition(x: origin.x + dx, y: origin.y + dy)
                if generator.material(at: cell) != .empty {
                    XCTFail("\(message()): \(cell) is \(generator.material(at: cell))", file: file, line: line)
                    return false
                }
            }
        }
        return true
    }

    /// The character fits the guide corridor every 8 rows from the top of
    /// the spawn room (y = -24) to the bottom (y = -32,760), except where its body
    /// meets a sanctuary room's hall floor, which turns the way aside to the
    /// exit hole (`StreamedSanctuaryGenerationTests` covers that way).
    func testSpineFootprintIsEmptyTopToBottom() {
        let generator = StreamedWorldGenerator(seed: seed)
        let hallFloors = generator.sanctuaries.map {
            -1 - ($0.crossingDepth + StreamedSanctuary.hallFloorRows.upperBound)...$0.hallFloorTopY
        }
        var steps = 0
        var hallFloorSteps = 0
        // The highest place at which the whole body is below the room's ceiling.
        let top = -StreamedWorldGenerator.spawnRoomDepth.lowerBound - FixtureCharacter.height
        for y in stride(from: top, through: -32_760, by: -8) {
            let body = y...(y + FixtureCharacter.height - 1)
            if hallFloors.contains(where: { $0.overlaps(body) }) {
                hallFloorSteps += 1
                continue
            }
            let centerX = StreamedRun.corridorCenterX(forBodyAt: y, generator: generator)
            let origin = CellPosition(x: centerX - FixtureCharacter.width / 2, y: y)
            guard assertFootprintEmpty(generator, origin: origin, "spine blocked at y \(y)") else { return }
            steps += 1
        }
        XCTAssertGreaterThan(hallFloorSteps, 0)
        XCTAssertEqual(steps + hallFloorSteps, 4_093)
    }

    /// The character fits each band's gallery every 8 columns across the
    /// interior (x = 8...16,375).
    func testGalleryFootprintIsEmptyAcrossWidthInEveryBand() {
        let generator = StreamedWorldGenerator(seed: seed)
        for band in 0..<StreamedWorldGenerator.bandCount {
            var steps = 0
            for x in stride(from: 8, through: 16_375 - FixtureCharacter.width + 1, by: 8) {
                let centerY = generator.galleryCenterY(band: band, atX: x + FixtureCharacter.width / 2)
                let origin = CellPosition(x: x, y: centerY - FixtureCharacter.height / 2)
                guard assertFootprintEmpty(generator, origin: origin, "band \(band) gallery blocked at x \(x)") else {
                    return
                }
                steps += 1
            }
            XCTAssertEqual(steps, 2_046)
            let depth = -1 - generator.galleryCenterY(band: band, atX: 8_192)
            XCTAssertEqual(generator.band(atX: 8_192, depth: depth), band, "gallery \(band) lies in its band")
        }
    }

    /// The nominal depths of each band lie clear of the wobbling boundaries:
    /// both ends are in the band at every 64th column.
    func testNominalDepthsMatchBandBoundaryRange() {
        XCTAssertEqual(StreamedWorldGenerator.bandSpacing * StreamedWorldGenerator.bandCount,
                       StreamedWorldGenerator.worldHeight)
        let expected = [8...4_159, 4_544...8_255, 8_640...12_351, 12_736...16_447,
                        16_832...20_543, 20_928...24_639, 25_024...28_735, 29_120...32_759]
        XCTAssertEqual((0..<StreamedWorldGenerator.bandCount).map(StreamedWorldGenerator.nominalDepths(band:)),
                       expected)
        let generator = StreamedWorldGenerator(seed: seed)
        for band in 0..<StreamedWorldGenerator.bandCount {
            let depths = StreamedWorldGenerator.nominalDepths(band: band)
            for x in stride(from: 0, to: 16_384, by: 64) {
                XCTAssertEqual(generator.band(atX: x, depth: depths.lowerBound), band, "band \(band) top at x \(x)")
                XCTAssertEqual(generator.band(atX: x, depth: depths.upperBound), band, "band \(band) bottom at x \(x)")
            }
        }
    }

    // MARK: - Criterion 4: content

    func testInteriorGenerationChunksHaveOpenFractionWithinBounds() {
        let generator = StreamedWorldGenerator(seed: seed)
        for i in 0..<64 {
            let gx = 1 + (7 * i) % 30
            let gy = -2 - (13 * i) % 62
            let cells = generator.materials(in: generationRect(gx: gx, gy: gy))
            let open = cells.reduce(0) { $0 + ($1 == .empty ? 1 : 0) }
            let fraction = Double(open) / Double(cells.count)
            XCTAssertGreaterThanOrEqual(fraction, 0.15, "generation chunk (\(gx), \(gy)) too closed")
            XCTAssertLessThanOrEqual(fraction, 0.70, "generation chunk (\(gx), \(gy)) too open")
        }
    }

    func testSampledDepthsContainAtLeastThreeNonEmptyMaterials() {
        let generator = StreamedWorldGenerator(seed: seed)
        var materials: Set<Material> = []
        // Four generation chunks across the width at one depth per band, all
        // inside the band, holding only its pocket materials.
        for band in 0..<StreamedWorldGenerator.bandCount {
            let gy = -1 - (StreamedWorldGenerator.bandSpacing * band + 1_024) / 512
            var bandMaterials: Set<Material> = []
            for gx in [4, 12, 20, 28] {
                let cells = generator.materials(in: generationRect(gx: gx, gy: gy))
                bandMaterials.formUnion(Set(cells).subtracting([.empty, .solid]))
                materials.formUnion(cells)
            }
            XCTAssertFalse(bandMaterials.isEmpty, "band \(band) has no pocket material")
            XCTAssertTrue(bandMaterials.isSubset(of: Set(StreamedWorldGenerator.pocketMaterials(band: band))),
                          "band \(band): \(bandMaterials)")
        }
        XCTAssertGreaterThanOrEqual(materials.subtracting([.empty]).count, 3)
        XCTAssertTrue(materials.isSuperset(of: [.solid, .slime, .ice, .lava, .pitch, .oil, .water, .gold, .blood,
                                                .gunpowder, .magicLiquid, .acid]), "\(materials)")
    }

    // MARK: - Border and chunk content

    func testBorderIsSolidAndChunkContentCarriesInitialThermal() {
        let generator = StreamedWorldGenerator(seed: seed)
        for cell in [CellPosition(x: 0, y: -1), CellPosition(x: 7, y: -5_000), CellPosition(x: 16_376, y: -9_000),
                     CellPosition(x: 8_192, y: -8), CellPosition(x: 8_192, y: -32_768)] {
            XCTAssertEqual(generator.material(at: cell), .solid, "\(cell)")
        }
        XCTAssertEqual(generator.material(at: CellPosition(x: generator.corridorCenterX(atY: -9), y: -9)), .empty)
        guard let lavaChunk = firstChunkWithPocket(generator, band: 6, containing: .lava) else {
            return XCTFail("no lava chunk in band 6")
        }
        let ambients = generator.tileAmbients(of: lavaChunk.position)
        XCTAssertEqual(ambients, TileAmbients(uniform: ThermalCellState.temperature(celsius: 35)))
        for (index, material) in lavaChunk.cells.enumerated() {
            let expected = material == .empty ? .zero
                : MaterialBehavior.forMaterial(material).initialThermalState(ambient: ambients[cellIndex: index])
            XCTAssertEqual(lavaChunk.thermalStates[index], expected)
            XCTAssertEqual(lavaChunk.velocityYQ8[index], 0)
            XCTAssertEqual(lavaChunk.travelRemainderQ8[index], 0)
        }
        XCTAssertTrue(lavaChunk.thermalStates.contains { $0 != .zero })
    }
}
