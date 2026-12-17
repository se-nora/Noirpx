import XCTest
@testable import SimulationCore

/// The generator's acting cells (pocket cells) per simulated region, times
/// the band's reaction growth, stay within 3/4 of
/// `StreamedWorld.maxActingCellsInSimulatedRegion`, the margin covering
/// unsampled regions. One method per band; each counts 6 seeded chunk-aligned
/// 576 × 576 regions (9 × 9 chunks) wholly inside the band's nominal depth,
/// and requires the band to hold acting cells at all.
final class StreamedWorldContentBudgetTests: XCTestCase {
    private let seed: UInt64 = 0x5717_EA3D_0000_0001
    private let regionChunks = 2 * StreamedWorld.simulatedRadius + 1
    /// Acting cells a band's pocket material reaches per generated acting
    /// cell once simulated: the band's `FACTOR` from `SimBenchmark --streaming`
    /// (`STREAMING_GROWTH`), measured on its moving camera path (phased,
    /// WORKERS=2); dwell not measured (a camera that stays put may grow more,
    /// follow-up `streamed-lava-dwell-growth`). Measured factors: 1 for bands
    /// 0 and 2 to 5; 2 for band 7, whose magic liquid transmutes its rock
    /// walls into acting products (live peak 92 over generated 74). Bands 1
    /// and 6, whose primary is lava, measured 1 on the descent alone (generated
    /// peaks 14 and 6) and keep an inherited floor of 9: the ratio the
    /// lava-only band of the four-band generator measured on its full-width
    /// traverse, since lava sets fire to every empty neighbor each turn and
    /// cools only over about 120,000 processed turns.
    private let reactionGrowth = [1, 9, 1, 1, 1, 1, 9, 2]

    private func assertBandWithinBudget(_ band: Int, file: StaticString = #filePath, line: UInt = #line) {
        let generator = StreamedWorldGenerator(seed: seed)
        // Nominal depth of the band, clear of the wobbling boundaries and the border.
        let depths = StreamedWorldGenerator.nominalDepths(band: band)
        let shallowest = depths.lowerBound
        let deepest = depths.upperBound
        let regionCells = regionChunks * 64
        // Top chunk rows T whose region (rows T - 8...T, depths -64T - 64 ...
        // -64T + 64 * 9 - 65) lies wholly inside [shallowest, deepest].
        let highestTop = (-shallowest - 64) >> 6
        let lowestTop = -((deepest - 64 * regionChunks + 65) >> 6)
        var shuffler = DeterministicShuffler(seed: 0xB0D6E7 + UInt64(band))
        var maximum = 0
        var total = 0
        for _ in 0..<6 {
            let topRow = highestTop - Int(shuffler.next() % UInt64(highestTop - lowestTop + 1))
            let leftColumn = Int(shuffler.next() % UInt64(256 - regionChunks + 1))
            let rect = CellRect(minX: leftColumn * 64, minY: (topRow - regionChunks + 1) * 64,
                                maxX: leftColumn * 64 + regionCells - 1, maxY: topRow * 64 + 63)
            XCTAssertGreaterThanOrEqual(-1 - rect.maxY, shallowest, file: file, line: line)
            XCTAssertLessThanOrEqual(-1 - rect.minY, deepest, file: file, line: line)
            let acting = generator.actingCellCount(in: rect)
            maximum = max(maximum, acting)
            total += acting
        }
        XCTAssertLessThanOrEqual(maximum * reactionGrowth[band], 3 * StreamedWorld.maxActingCellsInSimulatedRegion / 4,
                                 "band \(band) exceeds the acting-cell budget: maximum \(maximum)",
                                 file: file, line: line)
        XCTAssertGreaterThanOrEqual(total, 1, "band \(band) has no acting cells", file: file, line: line)
    }

    func testBand0ActingCellsWithinBudget() {
        assertBandWithinBudget(0)
    }

    func testBand1ActingCellsWithinBudget() {
        assertBandWithinBudget(1)
    }

    func testBand2ActingCellsWithinBudget() {
        assertBandWithinBudget(2)
    }

    func testBand3ActingCellsWithinBudget() {
        assertBandWithinBudget(3)
    }

    func testBand4ActingCellsWithinBudget() {
        assertBandWithinBudget(4)
    }

    func testBand5ActingCellsWithinBudget() {
        assertBandWithinBudget(5)
    }

    func testBand6ActingCellsWithinBudget() {
        assertBandWithinBudget(6)
    }

    func testBand7ActingCellsWithinBudget() {
        assertBandWithinBudget(7)
    }

    func testActingCellBudgetIsAMultipleOf256AtMost16384() {
        let budget = StreamedWorld.maxActingCellsInSimulatedRegion
        XCTAssertGreaterThan(budget, 0)
        XCTAssertEqual(budget % 256, 0, "budget \(budget)")
        XCTAssertLessThanOrEqual(budget, 16_384, "budget \(budget)")
    }
}
