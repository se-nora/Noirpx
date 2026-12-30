import WorldTestSupport
import XCTest
@testable import SimulationCore

/// The streamed world stacks the `CaveBiomeRoster` biomes as its depth bands:
/// one band per biome in roster order, each with two pocket materials derived
/// from its biome, and no band's materials leaking into another band.
final class StreamedBandPaletteTests: XCTestCase {
    private let seed: UInt64 = DailyWorld.seed
    private let generationChunkWidth = 512

    // MARK: - Roster order

    func testBandsAreTheRosterBiomesInOrder() {
        XCTAssertEqual(StreamedWorldGenerator.bandCount, CaveBiomeRoster.allSpecsCount)
        XCTAssertEqual(StreamedWorldGenerator.bandSpacing * StreamedWorldGenerator.bandCount,
                       StreamedWorldGenerator.worldHeight)
        XCTAssertEqual(StreamedWorldGenerator.bandNames,
                       (1...CaveBiomeRoster.allSpecsCount).map(CaveBiomeRoster.biomeName(forLevel:)))
        XCTAssertEqual(StreamedWorldGenerator.bandNames,
                       ["Mossy Surface", "Collapsed Mine", "Coal Works", "Flooded Galleries", "Frozen Vault",
                        "Fungal Hollow", "Ember Shafts", "Crystal Lab"])
    }

    // MARK: - Palette rule

    /// The palette rule, written independently of the generator: scores
    /// summed per material over the sub-bands that may place it, the best two
    /// by score then raw value, and the selector split by their scores.
    private func expectedPalette(_ biome: CaveBiomeConfig) -> (Material, Material, Int) {
        var scores: [Material: Int] = [:]
        for subBand in biome.bands {
            for (material, density) in subBand.densities where density.maxPlacements != 0 {
                scores[material, default: 0] += Int((density.multiplier * 100).rounded())
            }
        }
        func better(_ first: (key: Material, value: Int), _ second: (key: Material, value: Int)) -> Bool {
            first.value > second.value || (first.value == second.value && first.key.rawValue < second.key.rawValue)
        }
        let entries = scores.filter { $0.value > 0 }.map { (key: $0.key, value: $0.value) }
        let primary = entries.reduce(entries[0]) { better($1, $0) ? $1 : $0 }
        let rest = entries.filter { $0.key != primary.key }
        let secondary = rest.reduce(rest[0]) { better($1, $0) ? $1 : $0 }
        return (primary.key, secondary.key, 65_536 * primary.value / (primary.value + secondary.value))
    }

    func testPaletteTableFollowsTheRule() {
        let biomes = CaveBiomeRoster.biomes
        XCTAssertEqual(biomes.count, StreamedWorldGenerator.bandCount)
        let pinned: [(Material, Material, Int)] = [
            (.slime, .ice, 36_044), (.lava, .pitch, 35_404), (.pitch, .oil, 34_753), (.water, .slime, 40_960),
            (.ice, .gold, 42_281), (.slime, .blood, 40_398), (.lava, .gunpowder, 42_740), (.magicLiquid, .acid, 41_831),
        ]
        for band in 0..<StreamedWorldGenerator.bandCount {
            let palette = StreamedWorldGenerator.palettes[band]
            let expected = expectedPalette(biomes[band])
            XCTAssertEqual(palette.name, StreamedWorldGenerator.bandNames[band])
            XCTAssertEqual(palette.primary, expected.0, "band \(band) primary")
            XCTAssertEqual(palette.secondary, expected.1, "band \(band) secondary")
            XCTAssertEqual(palette.primaryBelow, expected.2, "band \(band) primaryBelow")
            XCTAssertEqual(palette.primary, pinned[band].0, "band \(band) pinned primary")
            XCTAssertEqual(palette.secondary, pinned[band].1, "band \(band) pinned secondary")
            XCTAssertEqual(palette.primaryBelow, pinned[band].2, "band \(band) pinned primaryBelow")
            XCTAssertEqual(StreamedWorldGenerator.pocketMaterials(band: band), [palette.primary, palette.secondary])
            for material in [palette.primary, palette.secondary] {
                let placeable = biomes[band].bands.contains { subBand in
                    subBand.densities[material].map { $0.maxPlacements != 0 && $0.multiplier > 0 } ?? false
                }
                XCTAssertTrue(placeable, "band \(band): \(material) is never placed by its biome")
            }
        }
    }

    // MARK: - Band content

    /// Per band, 8 seeded 512 × 512 rects inside its nominal depths shrunk by
    /// 512 rows, x in 512...15,360: every pocket cell holds a material of the
    /// band it lies in, and the band shows a material neither neighbor has.
    func testSampledPocketsHoldOnlyTheirBandsMaterials() {
        let generator = StreamedWorldGenerator(seed: seed)
        let span = generationChunkWidth
        for band in 0..<StreamedWorldGenerator.bandCount {
            let depths = StreamedWorldGenerator.nominalDepths(band: band)
            let shallowest = depths.lowerBound + 512
            let deepestTop = depths.upperBound - 512 - (span - 1)
            var shuffler = DeterministicShuffler(seed: 0xB10E + UInt64(band))
            var found: Set<Material> = []
            for _ in 0..<8 {
                let minX = 512 + Int(shuffler.next() % UInt64(15_360 - 512 - (span - 1) + 1))
                let topDepth = shallowest + Int(shuffler.next() % UInt64(deepestTop - shallowest + 1))
                let rect = CellRect(minX: minX, minY: -1 - (topDepth + span - 1), maxX: minX + span - 1,
                                    maxY: -1 - topDepth)
                let cells = generator.materials(in: rect)
                for (index, material) in cells.enumerated() where material != .empty && material != .solid {
                    let cell = CellPosition(x: rect.minX + index % span, y: rect.minY + index / span)
                    let cellBand = generator.band(at: cell)
                    XCTAssertEqual(cellBand, band, "\(cell) lies outside band \(band)")
                    guard StreamedWorldGenerator.pocketMaterials(band: cellBand).contains(material) else {
                        return XCTFail("band \(band): \(material) at \(cell) is not in its palette")
                    }
                    found.insert(material)
                }
            }
            var neighbors: Set<Material> = []
            for neighbor in [band - 1, band + 1] where (0..<StreamedWorldGenerator.bandCount).contains(neighbor) {
                neighbors.formUnion(StreamedWorldGenerator.pocketMaterials(band: neighbor))
            }
            XCTAssertFalse(found.subtracting(neighbors).isEmpty,
                           "band \(band) shows no material its neighbors lack: \(found)")
        }
    }

    // MARK: - Seams

    /// Focused form of the slow tier's
    /// `testDifferentPocketMaterialsAreNeverAdjacent`: per band one 256-wide
    /// rect, the top 512 rows for band 0 and, for the others, the rows 64 above
    /// to 576 below the nominal top, which hold the boundary to the band above
    /// and its blend zone. Per seed, the first of a few x offsets whose rect
    /// has pockets owned by each band beside that boundary and two pocket
    /// materials is taken; no rect generated on the way may have different
    /// pocket materials 8-adjacent.
    func testSampledBoundaryPocketMaterialsAreNeverAdjacent() {
        for seed in DailyWorld.seeds {
            assertSampledBoundaryPocketMaterialsAreNeverAdjacent(seed: seed)
        }
    }

    private func assertSampledBoundaryPocketMaterialsAreNeverAdjacent(seed: UInt64) {
        let pocketMaterials = Set((0..<StreamedWorldGenerator.bandCount).flatMap(StreamedWorldGenerator.pocketMaterials))
        let generator = StreamedWorldGenerator(seed: seed)
        let width = 256
        for band in 0..<StreamedWorldGenerator.bandCount {
            let topDepth = band == 0 ? 0 : StreamedWorldGenerator.bandSpacing * band - 64
            let rows = band == 0 ? 512 : 640
            let sampledBands: Set<Int> = band == 0 ? [0] : [band - 1, band]
            var exercised = false
            for minX in stride(from: 512, through: 15_872, by: 512) where !exercised {
                let rect = CellRect(minX: minX, minY: -1 - (topDepth + rows - 1), maxX: minX + width - 1,
                                    maxY: -1 - topDepth)
                let cells = generator.materials(in: rect)
                var materials: Set<Material> = []
                var bands: Set<Int> = []
                for (index, material) in cells.enumerated() where material != .empty && material != .solid {
                    let column = index % width
                    let row = index / width
                    let cell = CellPosition(x: rect.minX + column, y: rect.minY + row)
                    if pocketMaterials.contains(material) {
                        let depth = -1 - cell.y
                        let blend = generator.bandBlend(atX: cell.x, depth: depth)
                        guard let owner = generator.pocketOwnerBand(for: blend, atX: cell.x, depth: depth) else {
                            return XCTFail("seed \(seed) band \(band): pocket \(material) on the owner seam at \(cell)")
                        }
                        materials.insert(material)
                        bands.insert(owner)
                    }
                    for (dx, dy) in [(1, 0), (-1, 1), (0, 1), (1, 1)] {
                        let x = column + dx
                        let y = row + dy
                        guard x >= 0, x < width, y < rows else { continue }
                        let neighbor = cells[y * width + x]
                        guard neighbor != .empty && neighbor != .solid && neighbor != material else { continue }
                        return XCTFail("seed \(seed) band \(band): \(material) at \(cell) touches \(neighbor) "
                                       + "at (\(rect.minX + x), \(rect.minY + y))")
                    }
                }
                exercised = bands == sampledBands && materials.count >= 2
            }
            XCTAssertTrue(exercised, "seed \(seed) band \(band): no sample holds pockets owned by bands "
                          + "\(sampledBands.sorted()) in two materials")
        }
    }

    // MARK: - Generation and lookup per band

    /// Per band: a pocket-bearing generation chunk generated as one 512 × 512
    /// rect equals its 64 simulation chunks generated alone, and a second
    /// generator with the seed agrees.
    func testEveryBandGeneratesTheSameAloneAndInARect() throws {
        let generator = StreamedWorldGenerator(seed: seed)
        for band in 0..<StreamedWorldGenerator.bandCount {
            let gy = -1 - (StreamedWorldGenerator.bandSpacing * band + 1_024) / generationChunkWidth
            var pocketRect: (gx: Int, cells: [Material])?
            for gx in stride(from: 2, through: 30, by: 4) where pocketRect == nil {
                let rect = CellRect(minX: gx * generationChunkWidth, minY: gy * generationChunkWidth,
                                    maxX: (gx + 1) * generationChunkWidth - 1, maxY: (gy + 1) * generationChunkWidth - 1)
                let cells = generator.materials(in: rect)
                if cells.contains(where: { $0 != .empty && $0 != .solid }) { pocketRect = (gx, cells) }
            }
            let (gx, cells) = try XCTUnwrap(pocketRect, "band \(band) has no pocket-bearing generation chunk")
            XCTAssertTrue(cells == generator.generationChunkCells(gx: gx, gy: gy),
                          "band \(band): chunks alone differ from the rect")
            XCTAssertTrue(cells == StreamedWorldGenerator(seed: seed).generationChunkCells(gx: gx, gy: gy),
                          "band \(band): a second generator differs")
        }
    }

    /// Per band: the gallery's center and edge rows at columns across the
    /// world, and the `.gallery(band:)` start cell, lie in the band and carry
    /// its biome name.
    func testGalleriesAndGalleryStartsResolveToTheirBand() throws {
        let generator = StreamedWorldGenerator(seed: seed)
        let halfHeight = StreamedWorldGenerator.galleryHalfHeight
        for band in 0..<StreamedWorldGenerator.bandCount {
            let name = StreamedWorldGenerator.bandNames[band]
            for x in [16, 4_096, 9_216, 16_367] {
                let centerY = generator.galleryCenterY(band: band, atX: x)
                for y in [centerY - halfHeight, centerY, centerY + halfHeight] {
                    let cell = CellPosition(x: x, y: y)
                    XCTAssertEqual(generator.band(at: cell), band, "gallery \(band) row at \(cell)")
                    XCTAssertEqual(generator.biomeName(at: cell), name)
                }
            }
            let start = try StreamedRun.startPosition(.gallery(band: band), generator: generator)
            XCTAssertEqual(generator.band(at: start), band, "gallery:\(band) start at \(start)")
            XCTAssertEqual(generator.biomeName(at: start), name)
        }
    }

    /// Outside the world, `band(at:)` clamps to the top and bottom band.
    func testBandLookupClampsOutsideTheWorld() {
        let generator = StreamedWorldGenerator(seed: seed)
        XCTAssertEqual(generator.band(at: CellPosition(x: 8_192, y: 100)), 0)
        XCTAssertEqual(generator.band(at: CellPosition(x: -50, y: -10)), 0)
        XCTAssertEqual(generator.band(at: CellPosition(x: 8_192, y: -40_000)), StreamedWorldGenerator.bandCount - 1)
        XCTAssertEqual(generator.biomeName(at: CellPosition(x: 8_192, y: -40_000)), "Crystal Lab")
    }
}
