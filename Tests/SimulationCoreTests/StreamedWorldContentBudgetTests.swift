import XCTest
@testable import SimBenchmark
@testable import SimulationCore

/// The generator's acting cells (pocket cells) per simulated region, times
/// the band's charged growth factor, stay within 3/4 of
/// `StreamedWorld.maxActingCellsInSimulatedRegion`, the margin covering
/// unsampled regions. One method per band; each counts 6 seeded chunk-aligned
/// 576 × 576 regions (9 × 9 chunks) wholly inside the band's nominal depth,
/// and requires the band to hold acting cells at all.
final class StreamedWorldContentBudgetTests: XCTestCase {
    private let seed: UInt64 = 0x5717_EA3D_0000_0001
    private let regionChunks = 2 * StreamedWorld.simulatedRadius + 1
    private let actingLimit = 3 * StreamedWorld.maxActingCellsInSimulatedRegion / 4
    /// Acting cells a band's pocket material reaches per generated acting cell
    /// once simulated on its moving camera path: at least the band's `FACTOR`
    /// from the `STREAMING_GROWTH` lines of `SimBenchmark --streaming` (release
    /// build, phased schedule, WORKERS=2), which are 1, 3, 1, 1, 1, 1, 2, 1 on
    /// terrain version 4. Bands 1 and 6, whose primary is lava, keep an
    /// inherited floor of 9: the ratio the lava-only band of the four-band
    /// generator measured on its full-width traverse, since lava sets fire to
    /// every empty neighbor each turn and cools only over about 120,000
    /// processed turns. Band 7 keeps an inherited floor of 2: its magic liquid
    /// transmutes its rock walls into acting products, the more per generated
    /// cell the smaller the pocket.
    ///
    /// These constants are hand-copied: no test links them to the probe, so
    /// they must be re-measured and re-copied when the generator, the materials
    /// or the probe change.
    private let pathFactor = [1, 9, 1, 1, 1, 1, 9, 2]
    /// Acting cells a band's pocket material reaches per generated acting cell
    /// with the camera staying put: at least the band's `FACTOR` from the
    /// `STREAMING_DWELL` lines of `SimBenchmark --streaming` (same build,
    /// schedule and workers, `DWELL_TICKS=3600`), which are 1, 2, 1, 1, 1, 1,
    /// 2, 2 on terrain version 4. Bands 1 and 6 are charged their path floor.
    /// Band 7 keeps an inherited floor of 3, the ratio of a window of small
    /// pockets (49 generated acting cells, 108 live).
    /// `FACTOR` is the ratio of the densest of 28 fixed windows per band, not a
    /// bound over every pocket. Hand-copied like `pathFactor`, with the same
    /// re-measure rule.
    private let dwellFactor = [1, 2, 1, 1, 1, 1, 2, 3]
    /// Bands whose sampled maximum times their dwell factor exceeds
    /// `actingLimit`. Their charged factor stays the path factor, and the
    /// shortfall is a planning goal (`streamed-band-<n>-dwell-budget-shortfall`).
    private let overBudgetAtDwellFactor: Set<Int> = []

    /// The factor a band is charged: the larger of its path and dwell factors
    /// where the band fits the limit at its dwell factor, else the path factor.
    private func chargedFactor(path: Int, dwell: Int, maximum: Int, limit: Int) -> Int {
        maximum * dwell <= limit ? max(path, dwell) : path
    }

    /// The largest acting-cell count over 6 seeded regions wholly inside the
    /// band's nominal depth, and their total.
    private func sampledMaximum(band: Int, file: StaticString = #filePath, line: UInt = #line) -> (maximum: Int, total: Int) {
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
        return (maximum, total)
    }

    private func assertBandWithinBudget(_ band: Int, file: StaticString = #filePath, line: UInt = #line) {
        let sample = sampledMaximum(band: band, file: file, line: line)
        let charged = chargedFactor(path: pathFactor[band], dwell: dwellFactor[band],
                                    maximum: sample.maximum, limit: actingLimit)
        XCTAssertLessThanOrEqual(sample.maximum * charged, actingLimit,
                                 "band \(band) exceeds the acting-cell budget: maximum \(sample.maximum)",
                                 file: file, line: line)
        XCTAssertGreaterThanOrEqual(sample.total, 1, "band \(band) has no acting cells", file: file, line: line)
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

    func testBandOverBudgetAtItsDwellFactorKeepsItsPathFactor() {
        let computed = Set((0..<pathFactor.count).filter {
            sampledMaximum(band: $0).maximum * dwellFactor[$0] > actingLimit
        })
        XCTAssertEqual(overBudgetAtDwellFactor, computed,
                       "bands over \(actingLimit) at their dwell factor: \(computed.sorted())")
        for band in computed {
            let maximum = sampledMaximum(band: band).maximum
            XCTAssertEqual(chargedFactor(path: pathFactor[band], dwell: dwellFactor[band],
                                         maximum: maximum, limit: actingLimit),
                           pathFactor[band], "band \(band)")
        }
        XCTAssertEqual(chargedFactor(path: 1, dwell: 3, maximum: 10, limit: 100), 3)
        XCTAssertEqual(chargedFactor(path: 9, dwell: 2, maximum: 10, limit: 100), 9)
        XCTAssertEqual(chargedFactor(path: 1, dwell: 30, maximum: 10, limit: 100), 1)
    }

    func testChargedFactorIsAtLeastPathAndDwellWhereItFits() {
        for band in 0..<pathFactor.count {
            let maximum = sampledMaximum(band: band).maximum
            let charged = chargedFactor(path: pathFactor[band], dwell: dwellFactor[band],
                                        maximum: maximum, limit: actingLimit)
            XCTAssertGreaterThanOrEqual(charged, pathFactor[band], "band \(band)")
            if maximum * dwellFactor[band] <= actingLimit {
                XCTAssertGreaterThanOrEqual(charged, dwellFactor[band], "band \(band)")
            }
        }
    }

    // MARK: - Visible pockets

    /// World seeds of the gallery-start views. Fixed: a seed that fails means
    /// the pocket thresholds are wrong, not the seed.
    private let gallerySeeds: [UInt64] = [1, 0x5717_EA3D_0000_0001, 0x5717_EA3D_0000_0003, 0x0D1C_E5EE_D000_0042]

    /// Pocket cells a band must show at its gallery start: 64, or what the
    /// reaction factor it is charged leaves of 96 cells where that is fewer.
    private func requiredVisiblePockets(band: Int) -> Int {
        min(64, 96 / max(pathFactor[band], dwellFactor[band]))
    }

    /// In every band and seed, the 509 × 318-cell view centred on the band's
    /// gallery start holds at least the required number of generated cells of
    /// the band's own pocket materials.
    func testEveryGalleryStartViewShowsItsBandsPockets() throws {
        XCTAssertEqual((0..<StreamedWorldGenerator.bandCount).map(requiredVisiblePockets(band:)),
                       [64, 10, 64, 64, 64, 64, 10, 32])
        for seed in gallerySeeds {
            let generator = StreamedWorldGenerator(seed: seed)
            for band in 0..<StreamedWorldGenerator.bandCount {
                let start = try StreamedRun.startPosition(.gallery(band: band), generator: generator)
                let view = try StreamingBenchmark.viewport(at: start).visibleCellRange
                XCTAssertEqual([view.x.count, view.y.count], [509, 318])
                let rect = CellRect(minX: view.x.lowerBound, minY: view.y.lowerBound,
                                    maxX: view.x.upperBound, maxY: view.y.upperBound)
                let palette = Set(StreamedWorldGenerator.pocketMaterials(band: band))
                let count = generator.materials(in: rect).reduce(0) { $0 + (palette.contains($1) ? 1 : 0) }
                let required = requiredVisiblePockets(band: band)
                XCTAssertGreaterThanOrEqual(count, required, "band \(band) seed \(seed) shows \(count) pocket cells "
                                                + "at its gallery start, fewer than \(required)")
            }
        }
    }

    func testActingCellBudgetIsAMultipleOf256AtMost16384() {
        let budget = StreamedWorld.maxActingCellsInSimulatedRegion
        XCTAssertGreaterThan(budget, 0)
        XCTAssertEqual(budget % 256, 0, "budget \(budget)")
        XCTAssertLessThanOrEqual(budget, 16_384, "budget \(budget)")
    }
}
