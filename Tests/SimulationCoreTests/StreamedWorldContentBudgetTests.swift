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
    /// follow-up `streamed-lava-dwell-growth`). Bands 0 and 1 measured ratio
    /// 1.000, factor 1. Band 2 measured ratio 1.027, factor 2, and keeps 1
    /// here because bands 0 to 2 are a non-goal of the lava sizing (follow-up
    /// `streamed-band2-reaction-factor`). Lava sets fire to every empty
    /// neighbor each turn and cools only over about 120,000 processed turns,
    /// so band 3 measured ratio 9.000, factor 9; the path's overall
    /// acting-cell peak is 138 of the 256 budget, in band 0.
    private let reactionGrowth = [1, 1, 1, 9]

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
        // Band 3's pockets hold only lava, so there a total of at least one
        // proves the band still holds lava.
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
}
