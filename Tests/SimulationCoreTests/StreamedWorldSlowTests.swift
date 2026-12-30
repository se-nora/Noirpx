import WorldTestSupport
import XCTest
@testable import SimBenchmark
@testable import SimulationCore

/// Slow tier (NOIRPX_SLOW_TESTS=1) for the streamed world: the full
/// `--streaming` descent and traverse against the ceilings and the tick
/// budget, the replay script on 1 and 4 workers compared by digest on
/// every tick, and the generator's seams over full-width strips of every
/// band. A failure here is answered with a change, not a rerun.
final class StreamedWorldSlowTests: XCTestCase {
    private let seed: UInt64 = DailyWorld.seed

    /// Per band, 4 full-width 512-row strips starting at the band's nominal
    /// top `bandSpacing * band` and 1,024, 2,048 and 3,072 rows below it; the
    /// first holds the boundary to the band above and its blend zone. No two
    /// 8-adjacent cells hold different pocket materials: the material seam
    /// keeps a band's two materials apart and the owner seam keeps the pockets
    /// of the two bands sharing a blend zone apart.
    func testDifferentPocketMaterialsAreNeverAdjacent() throws {
        try skipUnlessSlowTier()
        let generator = StreamedWorldGenerator(seed: seed)
        let width = StreamedWorldGenerator.worldWidth
        let rows = 512
        for band in 0..<StreamedWorldGenerator.bandCount {
            var pocketMaterials: Set<Material> = []
            for offset in [0, 1_024, 2_048, 3_072] {
                let topDepth = StreamedWorldGenerator.bandSpacing * band + offset
                let rect = CellRect(minX: 0, minY: -1 - (topDepth + rows - 1), maxX: width - 1, maxY: -1 - topDepth)
                let cells = generator.materials(in: rect)
                for row in 0..<rows {
                    for column in 0..<width {
                        let material = cells[row * width + column]
                        guard material != .empty && material != .solid else { continue }
                        pocketMaterials.insert(material)
                        for (dx, dy) in [(1, 0), (-1, 1), (0, 1), (1, 1)] {
                            let x = column + dx
                            let y = row + dy
                            guard x >= 0, x < width, y < rows else { continue }
                            let neighbor = cells[y * width + x]
                            guard neighbor != .empty && neighbor != .solid && neighbor != material else { continue }
                            return XCTFail("band \(band): \(material) at (\(rect.minX + column), \(rect.minY + row)) "
                                           + "touches \(neighbor) at (\(rect.minX + x), \(rect.minY + y))")
                        }
                    }
                }
            }
            XCTAssertFalse(pocketMaterials.isEmpty, "band \(band) strips hold no pockets")
        }
    }

    /// The reference path equals the rect path on rects straddling every band
    /// boundary.
    func testPerCellReferenceMatchesRectsAcrossEveryBoundary() throws {
        try skipUnlessSlowTier()
        let generator = StreamedWorldGenerator(seed: seed)
        for k in 1..<StreamedWorldGenerator.bandCount {
            let topDepth = StreamedWorldGenerator.bandSpacing * k
            for minX in [16 + 1_024 * k, 5_000 + 1_024 * k, 9_000 + 1_024 * k] {
                let rect = CellRect(minX: minX, minY: -1 - (topDepth + 511), maxX: minX + 127, maxY: -1 - topDepth)
                let bands = Set(stride(from: topDepth, through: topDepth + 511, by: 8).map {
                    generator.band(at: CellPosition(x: minX, y: -1 - $0))
                })
                XCTAssertEqual(bands, [k - 1, k], "rect at x \(minX) must straddle boundary \(k)")
                let cells = generator.materials(in: rect)
                for (index, material) in cells.enumerated() {
                    let cell = CellPosition(x: rect.minX + index % 128, y: rect.minY + index / 128)
                    guard material == generator.material(at: cell) else {
                        return XCTFail("boundary \(k): \(cell) is \(material) in the rect, "
                                       + "\(generator.material(at: cell)) per cell")
                    }
                }
            }
        }
    }

    /// The tick budget is judged in instructions retired per tick
    /// (`STREAMING_TICK_WORK`); wall-clock tick times are printed for
    /// information only.
    func testFullDescentMeetsCeilingsAndTickBudget() throws {
        try skipUnlessSlowTier()
        let result = try StreamingBenchmark.run(screenshotsDirectory: nil)
        for line in result.lines {
            print(line)
        }
        XCTAssertEqual(result.failures, [], result.lines.joined(separator: "\n"))
        XCTAssertEqual(result.descentTicks, 4_096)
        XCTAssertEqual(result.traverseTicks, 2_048)
        XCTAssertEqual(result.workers, StreamingBenchmark.workerCount)
    }

    func testReplayDigestsEqualEveryTick() throws {
        try skipUnlessSlowTier()
        var first: [UInt64] = []
        let single = try StreamedWorldReplayTests.runScript(workers: 1) { _, world, _ in
            first.append(world.snapshot.digest)
        }
        var second: [UInt64] = []
        let parallel = try StreamedWorldReplayTests.runScript(workers: 4) { _, world, _ in
            second.append(world.snapshot.digest)
        }
        XCTAssertEqual(single.workerCount, 1)
        XCTAssertEqual(parallel.workerCount, 4)
        XCTAssertEqual(first.count, StreamedWorldReplayTests.lastIndex + 1)
        XCTAssertEqual(first, second)
    }
}
