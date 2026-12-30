import WorldTestSupport
import XCTest
@testable import SimulationCore

/// The streamed world's band boundaries as blend zones: terrain outside the
/// zones is unchanged, and simulated regions centred on a boundary stay within
/// the acting-cell budget.
final class StreamedWorldBlendTests: XCTestCase {
    private typealias Generator = StreamedWorldGenerator

    /// The worlds of `expectedOutsideZoneFingerprints`.
    private let pinnedSeeds: [UInt64] = [1, 0x5717_EA3D_0000_0001]
    private let boundaries = 1..<Generator.bandCount

    /// Whether a cell `offset` rows below its column's boundary lies in that
    /// boundary's blend zone: -64 < offset < 63.
    private func inBlendZone(offset: Int) -> Bool {
        offset > -64 && offset < 63
    }

    // MARK: - Outside the zones

    /// FNV-1a 64 over x, y and the raw material of every cell outside the
    /// blend zones in one 256 × 1,024 rect per boundary k, at x = 1,000 +
    /// 2,000k over depths 4,096k - 256 ..< 4,096k + 768, per seed.
    /// Pinned for terrain version 4.
    private let expectedOutsideZoneFingerprints: [UInt64] = [0x91E9_A442_40B8_29C4, 0xC96C_EF41_E8AE_D538]

    func testCellsOutsideBlendZonesMatchPinnedFingerprint() {
        let fingerprints = pinnedSeeds.map { seed -> UInt64 in
            let generator = Generator(seed: seed)
            var hash: UInt64 = 0xcbf2_9ce4_8422_2325
            func mix(_ byte: UInt8) {
                hash ^= UInt64(byte)
                hash = hash &* 0x0000_0100_0000_01b3
            }
            func mix(_ value: Int32) {
                let bits = UInt32(bitPattern: value)
                for shift in stride(from: 0, to: 32, by: 8) {
                    mix(UInt8(truncatingIfNeeded: bits >> shift))
                }
            }
            for k in boundaries {
                let minX = 1_000 + 2_000 * k
                let width = 256
                let topDepth = Generator.bandSpacing * k - 256
                let rows = 1_024
                let rect = CellRect(minX: minX, minY: -1 - (topDepth + rows - 1), maxX: minX + width - 1,
                                    maxY: -1 - topDepth)
                let boundaryDepths = (0..<width).map { generator.bandBoundaryDepth(k, atX: minX + $0) }
                let cells = generator.materials(in: rect)
                for (index, material) in cells.enumerated() {
                    let column = index % width
                    let y = rect.minY + index / width
                    guard !inBlendZone(offset: -1 - y - boundaryDepths[column]) else { continue }
                    mix(Int32(minX + column))
                    mix(Int32(y))
                    mix(material.rawValue)
                }
            }
            return hash
        }
        XCTAssertEqual(fingerprints, expectedOutsideZoneFingerprints,
                       "terrain outside the blend zones changed: "
                           + fingerprints.map { String(format: "0x%016llX", $0) }.joined(separator: ", "))
    }

    // MARK: - Acting-cell budget

    /// Per band, copied from `StreamedWorldContentBudgetTests.swift`:
    /// `pathFactor` and `dwellFactor`, with the same re-measure rule.
    private let pathFactor = [1, 9, 1, 1, 1, 1, 9, 2]
    private let dwellFactor = [1, 2, 1, 1, 1, 1, 2, 3]
    private let regionChunks = 2 * StreamedWorld.simulatedRadius + 1

    /// The factor a material is charged: the smallest over the bands whose
    /// palette holds it of the band's larger path or dwell factor, nil for a
    /// material no palette holds. A band's factor covers both its materials, so
    /// one it shares with a calmer band (pitch, with band 2) grows no faster
    /// than that band measures; the rest is its neighbour's growth.
    private func chargedFactor(_ material: Material) -> Int? {
        (0..<Generator.bandCount).filter { Generator.pocketMaterials(band: $0).contains(material) }
            .map { max(pathFactor[$0], dwellFactor[$0]) }.min()
    }

    /// Per boundary k and seed, 6 chunk-aligned 9 × 9-chunk regions whose
    /// centre chunk holds the boundary at its centre column, at 6 columns
    /// spread over the world: each region's acting cells, each charged its
    /// material's factor, stay within the budget. The densest zones (gunpowder
    /// at 9, boundaries 6 and 7) are charged up to 3,027 cells; simulated with
    /// every pocket opened and lit, such regions reach at most 1,419.
    func testBlendZonesStayWithinActingBudget() {
        XCTAssertEqual([Material.lava, .pitch, .gunpowder, .magicLiquid, .acid, .slime].map(chargedFactor),
                       [9, 1, 9, 3, 3, 1])
        let size = SimulationGrid.chunkSize
        for seed in DailyWorld.seeds {
            let generator = Generator(seed: seed)
            for k in boundaries {
                for index in 0..<6 {
                    let centerX = 1_200 + 2_700 * index + 97 * k
                    let center = ChunkPosition(cell: CellPosition(x: centerX,
                                                                  y: -1 - generator.bandBoundaryDepth(k, atX: centerX)))
                    let radius = regionChunks / 2
                    let rect = CellRect(minX: (center.x - radius) * size, minY: (center.y - radius) * size,
                                        maxX: (center.x + radius + 1) * size - 1,
                                        maxY: (center.y + radius + 1) * size - 1)
                    var weighted = 0
                    for material in generator.materials(in: rect) where MaterialBehavior.acts(for: material) {
                        guard let factor = chargedFactor(material) else {
                            return XCTFail("seed \(seed) boundary \(k): acting \(material) has no charged factor")
                        }
                        weighted += factor
                    }
                    XCTAssertLessThanOrEqual(weighted, StreamedWorld.maxActingCellsInSimulatedRegion,
                                             "seed \(seed) boundary \(k) region at x \(centerX)")
                }
            }
        }
    }

    // MARK: - Blend weight

    func testBlendWeightRisesFromZeroToFullAcrossTheZone() {
        XCTAssertEqual(Generator.blendWidth, 128)
        XCTAssertEqual([-65, -64, 0, 1, 62, 63, 64].map(Generator.blendWeight(offset:)), [0, 0, 128, 130, 253, 256, 256])
        var previous = Generator.blendWeight(offset: -200)
        for offset in -199...200 {
            let weight = Generator.blendWeight(offset: offset)
            XCTAssertGreaterThanOrEqual(weight, previous, "offset \(offset)")
            XCTAssertLessThanOrEqual(weight - previous, 3, "offset \(offset)")
            XCTAssertEqual(weight > 0 && weight < 256, inBlendZone(offset: offset), "offset \(offset)")
            previous = weight
        }
    }

    // MARK: - Adjacency lemmas

    /// Every boundary moves at most one row between neighbouring columns, over
    /// the whole world width.
    func testBoundaryMovesAtMostOneRowPerColumn() {
        for seed in DailyWorld.seeds {
            let generator = Generator(seed: seed)
            for k in boundaries {
                var previous = generator.bandBoundaryDepth(k, atX: 0)
                for x in 1..<Generator.worldWidth {
                    let depth = generator.bandBoundaryDepth(k, atX: x)
                    guard abs(depth - previous) <= 1 else {
                        return XCTFail("seed \(seed) boundary \(k) moves \(depth - previous) rows at x \(x)")
                    }
                    previous = depth
                }
            }
        }
    }

    /// The owner noise changes by at most 2,304 between 8-adjacent cells, the
    /// step `ownerSeamWidth` is sized for.
    func testOwnerNoiseStepBetweenNeighboursIsAtMost2304() {
        var pairs = 0
        var largest = 0
        for seed in DailyWorld.seeds {
            for (minX, minY) in [(3_000, -4_500), (11_111, -20_700)] {
                let width = 256
                let rows = 129
                let rect = CellRect(minX: minX, minY: minY, maxX: minX + width - 1, maxY: minY + rows - 1)
                var layer = Generator.RectLayer(Generator.pocketOwner, seed: seed, rect: rect)
                var values: [[Int]] = []
                for row in 0..<rows {
                    layer.prepareRow(minY + row)
                    values.append((0..<width).map { layer.value($0) })
                }
                for row in 0..<rows {
                    for column in 0..<width {
                        for (dx, dy) in [(1, 0), (-1, 1), (0, 1), (1, 1)] {
                            let x = column + dx
                            let y = row + dy
                            guard x >= 0, x < width, y < rows else { continue }
                            largest = max(largest, abs(values[y][x] - values[row][column]))
                            pairs += 1
                        }
                    }
                }
            }
        }
        XCTAssertGreaterThanOrEqual(pairs, 50_000)
        XCTAssertLessThanOrEqual(largest, 2_304)
        XCTAssertGreaterThan(2 * Generator.ownerSeamWidth - 5 * 256, 2_304)
    }

    // MARK: - Owner share

    /// The share (0...1) of `deeper` in `total` per eighth of the rows
    /// -64...62 below a boundary, nil where an eighth holds nothing.
    private func shares(deeper: [Int], total: [Int]) -> [Double?] {
        zip(deeper, total).map { $1 == 0 ? nil : Double($0) / Double($1) }
    }

    /// The eighth (0...7) of an offset in -64...62 below its boundary.
    private func eighth(offset: Int) -> Int? {
        (-64...62).contains(offset) ? (offset + 64) * 8 / 127 : nil
    }

    /// Shares rise across the eighths: at most 0.15 in the top one, within
    /// `middle` in the two middle ones, at least 0.85 in the bottom one.
    private func assertSharesRise(_ shares: [Double?], middle: ClosedRange<Double>, _ label: String,
                                  file: StaticString = #filePath, line: UInt = #line) {
        let known = shares.compactMap { $0 }
        guard known.count == 8 else { return XCTFail("\(label): an eighth is empty: \(shares)", file: file, line: line) }
        XCTAssertLessThanOrEqual(known[0], 0.15, "\(label): \(known)", file: file, line: line)
        XCTAssertTrue(middle.contains(known[3]), "\(label): \(known)", file: file, line: line)
        XCTAssertTrue(middle.contains(known[4]), "\(label): \(known)", file: file, line: line)
        XCTAssertGreaterThanOrEqual(known[7], 0.85, "\(label): \(known)", file: file, line: line)
        XCTAssertEqual(known, known.sorted(), "\(label): shares fall", file: file, line: line)
    }

    /// Per boundary and seed, over every fourth column and the rows -64...62
    /// below the boundary: the deeper band's share of the owned cells rises
    /// across the zone, and unmixed cells keep their hard band. The owner
    /// noise gathers toward its middle, so the share steepens around the
    /// boundary: its middle eighths measure 0.26 ... 0.73, inside 0.20 ... 0.80.
    func testDeeperOwnerShareRisesAcrossEveryZone() {
        for seed in DailyWorld.seeds {
            let generator = Generator(seed: seed)
            for k in boundaries {
                var deeper = [Int](repeating: 0, count: 8)
                var owned = [Int](repeating: 0, count: 8)
                for x in stride(from: 16, to: Generator.worldWidth - 16, by: 4) {
                    let boundary = generator.bandBoundaryDepth(k, atX: x)
                    for offset in -64...62 {
                        let depth = boundary + offset
                        let blend = generator.bandBlend(atX: x, depth: depth)
                        if blend.isMixed {
                            XCTAssertEqual([blend.shallowerBand, blend.deeperBand], [k - 1, k])
                        } else {
                            XCTAssertEqual(blend.deeperBand, generator.band(atX: x, depth: depth))
                            XCTAssertEqual(blend.shallowerBand, blend.deeperBand)
                        }
                        guard let owner = generator.pocketOwnerBand(for: blend, atX: x, depth: depth),
                              let bucket = eighth(offset: offset) else { continue }
                        XCTAssertTrue(owner == k - 1 || owner == k, "owner \(owner) at boundary \(k)")
                        owned[bucket] += 1
                        deeper[bucket] += owner == k ? 1 : 0
                    }
                }
                assertSharesRise(shares(deeper: deeper, total: owned), middle: 0.20...0.80,
                                 "seed \(seed) boundary \(k) owner share")
            }
        }
    }

    // MARK: - Zone pockets

    /// One full-width strip around boundary `k`: the rows its zone reaches in
    /// some column, with each column's boundary depth.
    private struct Strip {
        let rect: CellRect
        let boundaryDepths: [Int]
        let cells: [Material]
        var width: Int { boundaryDepths.count }

        init(_ generator: Generator, boundary k: Int) {
            boundaryDepths = (0..<Generator.worldWidth).map { generator.bandBoundaryDepth(k, atX: $0) }
            let top = (boundaryDepths.min() ?? 0) - 64
            let bottom = (boundaryDepths.max() ?? 0) + 62
            rect = CellRect(minX: 0, minY: -1 - bottom, maxX: Generator.worldWidth - 1, maxY: -1 - top)
            cells = generator.materials(in: rect)
        }

        func cell(_ index: Int) -> CellPosition {
            CellPosition(x: rect.minX + index % width, y: rect.minY + index / width)
        }

        /// Rows of the cell at `index` below its column's boundary.
        func offset(_ index: Int) -> Int {
            -1 - (rect.minY + index / width) - boundaryDepths[index % width]
        }
    }

    /// Per material raw value, whether a palette holds it.
    private let isPaletteMaterial: [Bool] = {
        let materials = Set((0..<Generator.bandCount).flatMap(Generator.pocketMaterials(band:)))
        return (0...255).map { raw in Material(rawValue: UInt8(raw)).map(materials.contains) ?? false }
    }()

    /// Whether `material` is a palette's: sanctuary walls also sit beside the
    /// boundaries.
    private func isPocket(_ material: Material) -> Bool {
        isPaletteMaterial[Int(material.rawValue)]
    }

    /// The pocket cells in the rows -64...62 below boundary `k`, with their
    /// offsets, generated in 64-column slabs that each span only the rows the
    /// zone reaches in that slab.
    private func zonePockets(_ generator: Generator, boundary k: Int) -> [(material: Material, offset: Int)] {
        let slabWidth = 64
        var pockets: [(material: Material, offset: Int)] = []
        for minX in stride(from: 0, to: Generator.worldWidth, by: slabWidth) {
            let depths = (minX..<minX + slabWidth).map { generator.bandBoundaryDepth(k, atX: $0) }
            let top = (depths.min() ?? 0) - 64
            let bottom = (depths.max() ?? 0) + 62
            let rect = CellRect(minX: minX, minY: -1 - bottom, maxX: minX + slabWidth - 1, maxY: -1 - top)
            for (index, material) in generator.materials(in: rect).enumerated() where isPocket(material) {
                let offset = -1 - (rect.minY + index / slabWidth) - depths[index % slabWidth]
                if (-64...62).contains(offset) { pockets.append((material, offset)) }
            }
        }
        return pockets
    }

    /// Boundaries 3, 4 and 5 join bands with equal pocket thresholds and
    /// disjoint palettes: pooled over the three boundaries and the daily seeds,
    /// the deeper palette's share of the pocket cells rises across the zone, and
    /// both bands' primaries meet in its middle quarter. One strip holds about 400
    /// pocket cells per eighth, in clumps, too few to measure a share on; pooled,
    /// the middle eighths measure 0.32 ... 0.66 over 200 seeds, inside
    /// 0.25 ... 0.75.
    func testDeeperPaletteShareRisesOnEqualThresholdBoundaries() {
        var deeper = [Int](repeating: 0, count: 8)
        var pockets = [Int](repeating: 0, count: 8)
        for k in [3, 4, 5] {
            XCTAssertEqual(Generator.pocketAbove[k - 1], Generator.pocketAbove[k])
            let shallower = Set(Generator.pocketMaterials(band: k - 1))
            let deeperMaterials = Set(Generator.pocketMaterials(band: k))
            XCTAssertTrue(shallower.isDisjoint(with: deeperMaterials))
            var middle: Set<Material> = []
            for seed in DailyWorld.seeds {
                for (material, offset) in zonePockets(Generator(seed: seed), boundary: k) {
                    guard shallower.contains(material) || deeperMaterials.contains(material) else {
                        return XCTFail("seed \(seed) boundary \(k): \(material) at offset \(offset)")
                    }
                    guard let bucket = eighth(offset: offset) else { continue }
                    pockets[bucket] += 1
                    deeper[bucket] += deeperMaterials.contains(material) ? 1 : 0
                    if bucket == 3 || bucket == 4 { middle.insert(material) }
                }
            }
            XCTAssertTrue(middle.isSuperset(of: [Generator.palettes[k - 1].primary, Generator.palettes[k].primary]),
                          "boundary \(k) middle quarter holds \(middle)")
        }
        assertSharesRise(shares(deeper: deeper, total: pockets), middle: 0.25...0.75,
                         "palette share, pockets per eighth \(pockets)")
    }

    /// Per seed and boundary, the zone strip: no two 8-adjacent pocket cells
    /// differ in material or owner, and the zone holds an owner-seam cell.
    /// Per seed, the mixed cells hold at least 100 pocket cells owned by the
    /// band above a boundary and 100 owned by the band below one, and pockets
    /// reach the rows around a boundary that the band seam held as rock.
    func testZonePocketsOfDifferentOwnersAreNeverAdjacent() {
        for seed in DailyWorld.seeds {
            let generator = Generator(seed: seed)
            var besideBoundary = 0
            var mixedPocketsPerSeed = [0, 0]
            for k in boundaries {
                let strip = Strip(generator, boundary: k)
                let width = strip.width
                var owners = [Int8](repeating: -1, count: strip.cells.count)
                var mixedPockets = [0, 0]
                for (index, material) in strip.cells.enumerated() where isPocket(material) {
                    let cell = strip.cell(index)
                    let depth = -1 - cell.y
                    let blend = generator.bandBlend(atX: cell.x, depth: depth)
                    guard let owner = generator.pocketOwnerBand(for: blend, atX: cell.x, depth: depth) else {
                        return XCTFail("seed \(seed) boundary \(k): pocket \(material) on the owner seam at \(cell)")
                    }
                    XCTAssertTrue(Generator.pocketMaterials(band: owner).contains(material),
                                  "seed \(seed): \(material) at \(cell) is not in owner \(owner)'s palette")
                    owners[index] = Int8(owner)
                    if blend.isMixed { mixedPockets[owner == k ? 1 : 0] += 1 }
                    if (-2...1).contains(strip.offset(index)) { besideBoundary += 1 }
                }
                let seamCell = strip.cells.indices.contains { index in
                    guard strip.cells[index] == .solid, inBlendZone(offset: strip.offset(index)) else { return false }
                    let cell = strip.cell(index)
                    let blend = generator.bandBlend(atX: cell.x, depth: -1 - cell.y)
                    return generator.pocketOwnerBand(for: blend, atX: cell.x, depth: -1 - cell.y) == nil
                }
                mixedPocketsPerSeed = zip(mixedPocketsPerSeed, mixedPockets).map { $0 + $1 }
                XCTAssertTrue(seamCell, "seed \(seed) boundary \(k) has no owner-seam cell")
                let rows = strip.cells.count / width
                for (index, material) in strip.cells.enumerated() where isPocket(material) {
                    let column = index % width
                    let row = index / width
                    for (dx, dy) in [(1, 0), (-1, 1), (0, 1), (1, 1)] {
                        let x = column + dx
                        let y = row + dy
                        guard x >= 0, x < width, y < rows else { continue }
                        let neighbor = y * width + x
                        guard isPocket(strip.cells[neighbor]) else { continue }
                        guard strip.cells[neighbor] == material, owners[neighbor] == owners[index] else {
                            return XCTFail("seed \(seed) boundary \(k): \(material) of band \(owners[index]) at "
                                           + "\(strip.cell(index)) touches \(strip.cells[neighbor]) of band "
                                           + "\(owners[neighbor]) at \(strip.cell(neighbor))")
                        }
                    }
                }
            }
            XCTAssertGreaterThanOrEqual(mixedPocketsPerSeed.min() ?? 0, 100,
                                        "seed \(seed) mixed pockets above and below \(mixedPocketsPerSeed)")
            XCTAssertGreaterThan(besideBoundary, 0, "seed \(seed): no pocket beside any boundary")
        }
    }

    // MARK: - Rect path

    /// `materials(in:)` equals `material(at:)` on rects centred on each
    /// boundary, on tall rects reaching from one zone's rows into the next
    /// one's, and on rects clamped by the world's sides.
    func testRectPathMatchesReferenceInBlendZones() {
        for seed in DailyWorld.seeds {
            let generator = Generator(seed: seed)
            var rects: [CellRect] = []
            for k in boundaries {
                let x = 700 + 2_100 * k
                let depth = generator.bandBoundaryDepth(k, atX: x)
                rects.append(CellRect(minX: x - 80, minY: -1 - (depth + 90), maxX: x + 80, maxY: -1 - (depth - 90)))
                if k < Generator.bandCount - 1 {
                    let top = Generator.bandSpacing * k + 32
                    rects.append(CellRect(minX: x + 300, minY: -1 - (top + Generator.bandSpacing + 480),
                                          maxX: x + 305, maxY: -1 - top))
                }
            }
            for k in [1, 7] {
                let leftDepth = generator.bandBoundaryDepth(k, atX: 0)
                rects.append(CellRect(minX: -8, minY: -1 - (leftDepth + 70), maxX: 120, maxY: -1 - (leftDepth - 70)))
                let rightDepth = generator.bandBoundaryDepth(k, atX: Generator.worldWidth - 1)
                rects.append(CellRect(minX: Generator.worldWidth - 120, minY: -1 - (rightDepth + 70),
                                      maxX: Generator.worldWidth + 7, maxY: -1 - (rightDepth - 70)))
            }
            for rect in rects {
                let width = rect.maxX - rect.minX + 1
                let cells = generator.materials(in: rect)
                for (index, material) in cells.enumerated() {
                    let cell = CellPosition(x: rect.minX + index % width, y: rect.minY + index / width)
                    let expected = generator.material(at: cell)
                    guard material == expected else {
                        return XCTFail("seed \(seed): \(cell) is \(material) in \(rect), \(expected) per cell")
                    }
                }
            }
        }
    }

    // MARK: - Contract

    func testTerrainVersionIsFour() {
        XCTAssertEqual(Generator.terrainVersion, 4)
    }
}
