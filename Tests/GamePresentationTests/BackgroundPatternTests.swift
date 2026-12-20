import XCTest
@testable import GamePresentation
@testable import SimulationCore

final class BackgroundPatternTests: XCTestCase {
    private let tileSize = BackgroundPattern.tileSize

    private func rgba(_ color: UInt32) -> (r: Int, g: Int, b: Int, a: Int) {
        let value = UInt32(littleEndian: color)
        return (Int(value & 0xff), Int((value >> 8) & 0xff), Int((value >> 16) & 0xff), Int(value >> 24))
    }

    private func luma(r: Int, g: Int, b: Int) -> Double {
        0.299 * Double(r) + 0.587 * Double(g) + 0.114 * Double(b)
    }

    /// Mean RGB, mean luma and luma standard deviation over one style's tile.
    private func tileStatistics(style: UInt8) -> (mean: (r: Double, g: Double, b: Double), luma: Double, lumaStd: Double) {
        var sumR = 0.0, sumG = 0.0, sumB = 0.0, sumLuma = 0.0, sumLumaSquared = 0.0
        for y in 0..<tileSize {
            for x in 0..<tileSize {
                let texel = rgba(BackgroundPattern.color(worldX: x, worldY: y, style: style))
                let value = luma(r: texel.r, g: texel.g, b: texel.b)
                sumR += Double(texel.r)
                sumG += Double(texel.g)
                sumB += Double(texel.b)
                sumLuma += value
                sumLumaSquared += value * value
            }
        }
        let count = Double(tileSize * tileSize)
        let meanLuma = sumLuma / count
        return ((sumR / count, sumG / count, sumB / count), meanLuma,
                (sumLumaSquared / count - meanLuma * meanLuma).squareRoot())
    }

    func testStylesCoverTheRosterBiomesInRosterOrder() {
        let rosterNames = (0..<CaveBiomeRoster.allSpecsCount).map { CaveBiomeRoster.biomeName(forLevel: $0 + 1) }
        XCTAssertEqual(rosterNames.count, 8)
        XCTAssertEqual(BackgroundPattern.biomeNames, rosterNames)
        XCTAssertEqual(Set(rosterNames), Set(CaveBiomeRoster.registry.allBiomeNames))
        XCTAssertEqual(BackgroundPattern.styles.count, rosterNames.count)
        XCTAssertEqual(BackgroundPattern.styles.map(\.motif), BackgroundMotif.allCases)
        for (index, name) in rosterNames.enumerated() {
            XCTAssertEqual(BackgroundPattern.styleIndex(forBiome: name), UInt8(index), name)
        }
    }

    func testStyleIndexIsNilForNamesOutsideTheRoster() {
        for name in ["surface", "sanctuary", "", "coal works", "Nope"] {
            XCTAssertNil(BackgroundPattern.styleIndex(forBiome: name), name)
        }
    }

    func testEveryStyleIsDarkerThanRockButBrighterThanTheLegacyFloor() throws {
        let solid = try XCTUnwrap(MaterialPresentation.of(.solid).palette)
        let solidLuma = solid.map { luma(r: Int($0 & 0xff), g: Int(($0 >> 8) & 0xff), b: Int(($0 >> 16) & 0xff)) }
            .reduce(0, +) / Double(solid.count)
        let ceiling = 0.45 * solidLuma
        print("BackgroundPattern solid palette mean luma \(solidLuma), ceiling \(ceiling)")
        for (index, name) in BackgroundPattern.biomeNames.enumerated() {
            let statistics = tileStatistics(style: UInt8(index))
            print(String(format: "BackgroundPattern %@ mean luma %.2f luma std %.2f mean RGB (%.1f, %.1f, %.1f)",
                         name, statistics.luma, statistics.lumaStd,
                         statistics.mean.r, statistics.mean.g, statistics.mean.b))
            XCTAssertGreaterThanOrEqual(statistics.luma, 24.0, name)
            XCTAssertLessThanOrEqual(statistics.luma, ceiling, name)
            XCTAssertGreaterThanOrEqual(statistics.lumaStd, 2.0, "\(name) must be textured")
        }
    }

    func testEveryPairOfStylesDiffersInMeanColour() {
        let means = BackgroundPattern.biomeNames.indices.map { tileStatistics(style: UInt8($0)).mean }
        var smallest = Double.infinity
        for first in means.indices {
            for second in means.indices where second > first {
                let distance = ((means[first].r - means[second].r) * (means[first].r - means[second].r)
                    + (means[first].g - means[second].g) * (means[first].g - means[second].g)
                    + (means[first].b - means[second].b) * (means[first].b - means[second].b)).squareRoot()
                print(String(format: "BackgroundPattern distance %@ / %@ %.2f", BackgroundPattern.biomeNames[first],
                             BackgroundPattern.biomeNames[second], distance))
                smallest = min(smallest, distance)
                XCTAssertGreaterThanOrEqual(distance, 8.0,
                                            "\(BackgroundPattern.biomeNames[first]) vs \(BackgroundPattern.biomeNames[second])")
            }
        }
        print(String(format: "BackgroundPattern smallest pairwise distance %.2f", smallest))
    }

    func testEveryTexelIsOpaque() {
        for style in BackgroundPattern.styles.indices {
            for y in 0..<tileSize {
                for x in 0..<tileSize {
                    XCTAssertEqual(rgba(BackgroundPattern.color(worldX: x, worldY: y, style: UInt8(style))).a, 255)
                }
            }
        }
    }

    func testColorRepeatsEveryTileInBothAxes() {
        let coordinates = [-300, -1, 0, 5, 16_383]
        for style in BackgroundPattern.styles.indices {
            for x in coordinates {
                for y in coordinates {
                    let color = BackgroundPattern.color(worldX: x, worldY: y, style: UInt8(style))
                    XCTAssertEqual(BackgroundPattern.color(worldX: x + tileSize, worldY: y, style: UInt8(style)), color)
                    XCTAssertEqual(BackgroundPattern.color(worldX: x, worldY: y - tileSize, style: UInt8(style)), color)
                }
            }
        }
    }

    func testLegacyStyleIndexGivesTheLegacyColour() {
        XCTAssertEqual(BackgroundPattern.legacyColor, UInt32(0xff1f140f).littleEndian)
        XCTAssertEqual(BackgroundPattern.color(worldX: 3, worldY: -9, style: BackgroundPattern.legacyStyleIndex),
                       BackgroundPattern.legacyColor)
    }

    private func assertFillMatchesPerCellColor(_ source: BackgroundBiomeSource, style: (Int, Int) -> UInt8,
                                               file: StaticString = #filePath, line: UInt = #line) {
        let width = 200
        let height = 90
        let originX = -70
        let topY = -3
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        BackgroundPattern.fill(&pixels, width: width, height: height, originX: originX, topY: topY, source: source)
        var mismatches = 0
        pixels.withUnsafeBytes { bytes in
            for row in 0..<height {
                for column in 0..<width {
                    let worldX = originX + column
                    let worldY = topY - row
                    let expected = BackgroundPattern.color(worldX: worldX, worldY: worldY, style: style(worldX, worldY))
                    let actual = bytes.loadUnaligned(fromByteOffset: (row * width + column) * 4, as: UInt32.self)
                    if actual != expected { mismatches += 1 }
                }
            }
        }
        XCTAssertEqual(mismatches, 0, "fill must equal color(worldX:worldY:style:) per cell", file: file, line: line)
    }

    func testUniformFillEqualsPerCellColor() {
        for style in BackgroundPattern.styles.indices {
            assertFillMatchesPerCellColor(.uniform(style: UInt8(style))) { _, _ in UInt8(style) }
        }
    }

    func testColumnsFillEqualsPerCellColor() {
        // Columns -70...-1 in band 2 then 3 at depth 40; columns 0...129 in band 5 then 6 at depth 60.
        var firstBand = [UInt8](repeating: 2, count: 70) + [UInt8](repeating: 5, count: 130)
        firstBand[0] = 7
        var boundaryOffsets: [Int32] = [0]
        var boundaries: [Int32] = []
        for column in 0..<200 {
            if column > 0 { boundaries.append(column < 70 ? 40 : 60) }
            boundaryOffsets.append(Int32(boundaries.count))
        }
        let columns = BackgroundBiomeColumns(minX: -70, minDepth: 2, maxDepth: 92, firstBand: firstBand,
                                             boundaryOffsets: boundaryOffsets, boundaries: boundaries,
                                             bandStyle: [0, 1, 2, 3, 4, 5, 6, BackgroundPattern.legacyStyleIndex])
        assertFillMatchesPerCellColor(.columns(columns)) { x, y in columns.style(atX: x, depth: -1 - y) }
    }

    func testColumnsFillEqualsPerPixelStyleLookupAcrossRegions() {
        // 150 columns from x = 40; depths 10...60; column c has c % 4 boundaries (0 to 3) at pseudo-random depths.
        var firstBand: [UInt8] = []
        var boundaryOffsets: [Int32] = [0]
        var boundaries: [Int32] = []
        var seed: UInt32 = 12345
        func next() -> UInt32 {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return seed >> 8
        }
        for column in 0..<150 {
            firstBand.append(UInt8(column % 2))
            var depths = (0..<(column % 4)).map { _ in Int32(11 + next() % 50) }
            depths.sort()
            boundaries.append(contentsOf: depths)
            boundaryOffsets.append(Int32(boundaries.count))
        }
        let columns = BackgroundBiomeColumns(minX: 40, minDepth: 10, maxDepth: 60, firstBand: firstBand,
                                             boundaryOffsets: boundaryOffsets, boundaries: boundaries,
                                             bandStyle: [1, 4, 6, 2, BackgroundPattern.legacyStyleIndex,
                                                         0, 3, 5, 1, 2])
        // (originX, topY, width, height): straddling the span, left/right of it, above minDepth, below maxDepth,
        // width 1, wider than one tile, and a region fully inside.
        let regions: [(Int, Int, Int, Int)] = [
            (40, -11, 150, 51), (20, -1, 200, 90), (-100, -20, 90, 40), (300, -20, 60, 40),
            (100, -30, 1, 25), (0, 5, 260, 100), (70, -35, 129, 20), (45, -12, 33, 49), (150, -60, 3, 70),
        ]
        for (originX, topY, width, height) in regions {
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            BackgroundPattern.fill(&pixels, width: width, height: height, originX: originX, topY: topY,
                                   source: .columns(columns))
            var mismatches = 0
            pixels.withUnsafeBytes { bytes in
                for row in 0..<height {
                    for column in 0..<width {
                        let worldX = originX + column
                        let worldY = topY - row
                        let style = columns.style(atX: worldX, depth: -1 - worldY)
                        let expected = BackgroundPattern.color(worldX: worldX, worldY: worldY, style: style)
                        let actual = bytes.loadUnaligned(fromByteOffset: (row * width + column) * 4, as: UInt32.self)
                        if actual != expected { mismatches += 1 }
                    }
                }
            }
            XCTAssertEqual(mismatches, 0, "region (\(originX), \(topY), \(width), \(height)) differs from the per-pixel lookup")
        }
    }

    func testNoneFillWritesTheLegacyBytes() {
        let width = 200
        let height = 90
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        BackgroundPattern.fill(&pixels, width: width, height: height, originX: -70, topY: -3, source: .none)
        let legacy = [UInt32](repeating: UInt32(0xff1f140f).littleEndian, count: width * height)
        XCTAssertEqual(pixels, legacy.withUnsafeBytes { Array($0) })
        XCTAssertEqual(Array(pixels[0..<4]), [0x0f, 0x14, 0x1f, 0xff])
    }
}
