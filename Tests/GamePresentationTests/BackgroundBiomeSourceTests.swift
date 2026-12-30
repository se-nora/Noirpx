import WorldTestSupport
import XCTest
@testable import GamePresentation
import SimulationCore

final class BackgroundBiomeSourceTests: XCTestCase {
    private let generator = StreamedWorldGenerator(seed: DailyWorld.seed)

    private func chunks(x: ClosedRange<Int>, y: ClosedRange<Int>) -> Set<ChunkPosition> {
        Set(x.flatMap { chunkX in y.map { ChunkPosition(x: chunkX, y: $0) } })
    }

    private struct UnexpectedSource: Error {
        let source: BackgroundBiomeSource
    }

    /// Chunks x 0...3, y -264...-257: depths 16,384...16,895, across boundary 4.
    private func boundaryColumns() throws -> BackgroundBiomeColumns {
        let source = BackgroundBiomeSource.streamed(generator: generator, residentChunks: chunks(x: 0...3, y: -264 ... -257))
        guard case .columns(let columns) = source else { throw UnexpectedSource(source: source) }
        return columns
    }

    func testResidentSpanAcrossABoundaryGivesColumns() throws {
        let columns = try boundaryColumns()
        XCTAssertEqual(columns.minX, 0)
        XCTAssertEqual(columns.minDepth, 16_384)
        XCTAssertEqual(columns.maxDepth, 16_895)
        XCTAssertEqual(columns.firstBand.count, 256)
        XCTAssertEqual(columns.boundaryOffsets.count, 257)
        let upper = try XCTUnwrap(BackgroundPattern.styleIndex(forBiome: StreamedWorldGenerator.bandNames[3]))
        let lower = try XCTUnwrap(BackgroundPattern.styleIndex(forBiome: StreamedWorldGenerator.bandNames[4]))
        for column in 0..<256 {
            let boundary = generator.bandBoundaryDepth(4, atX: column)
            XCTAssertTrue((16_448...16_832).contains(boundary))
            XCTAssertEqual(columns.firstBand[column], 3)
            let range = Int(columns.boundaryOffsets[column])..<Int(columns.boundaryOffsets[column + 1])
            XCTAssertEqual(range.count, 1, "column \(column) holds exactly boundary 4")
            XCTAssertEqual(columns.boundaries[range].first.map(Int.init), boundary)
            XCTAssertEqual(columns.style(atX: column, depth: columns.minDepth), upper)
            XCTAssertEqual(columns.style(atX: column, depth: columns.maxDepth), lower)
        }
    }

    func testBoundaryDepthBelongsToTheNewBandLikeTheGenerator() throws {
        let columns = try boundaryColumns()
        let upper = try XCTUnwrap(BackgroundPattern.styleIndex(forBiome: StreamedWorldGenerator.bandNames[3]))
        let lower = try XCTUnwrap(BackgroundPattern.styleIndex(forBiome: StreamedWorldGenerator.bandNames[4]))
        for x in [0, 17, 128, 255] {
            let boundary = generator.bandBoundaryDepth(4, atX: x)
            XCTAssertEqual(columns.style(atX: x, depth: boundary), lower, "depth == boundary is band 4 at x \(x)")
            XCTAssertEqual(columns.style(atX: x, depth: boundary - 1), upper, "depth above boundary is band 3 at x \(x)")
        }
    }

    func testBandBoundaryDepthSentinelsAtTheWorldEdges() {
        XCTAssertEqual(generator.bandBoundaryDepth(0, atX: 100), Int.min)
        XCTAssertEqual(generator.bandBoundaryDepth(StreamedWorldGenerator.bandCount, atX: 100), Int.max)
    }

    func testStyleClampsColumnsOutsideTheSpanToTheEdgeColumns() throws {
        let columns = try boundaryColumns()
        let leftBoundary = generator.bandBoundaryDepth(4, atX: 0)
        let rightBoundary = generator.bandBoundaryDepth(4, atX: 255)
        for depth in [16_000, leftBoundary - 1, leftBoundary, rightBoundary - 1, rightBoundary, 17_500] {
            XCTAssertEqual(columns.style(atX: -500, depth: depth), columns.style(atX: 0, depth: depth))
            XCTAssertEqual(columns.style(atX: 900, depth: depth), columns.style(atX: 255, depth: depth))
        }
    }

    func testStyleClampsDepthsOutsideTheSpanToTheEdgeBands() throws {
        let columns = try boundaryColumns()
        XCTAssertEqual(columns.style(atX: 40, depth: -50), columns.style(atX: 40, depth: columns.minDepth))
        XCTAssertEqual(columns.style(atX: 40, depth: 30_000), columns.style(atX: 40, depth: columns.maxDepth))
    }

    func testNoResidentChunksGivesNone() {
        XCTAssertEqual(BackgroundBiomeSource.streamed(generator: generator, residentChunks: []), .none)
    }

    func testSpanInsideOneBandGivesUniform() throws {
        // Chunks y -161...-160 hold depths 10,176...10,303, between boundary 2 (at most 8,640) and 3.
        let source = BackgroundBiomeSource.streamed(generator: generator, residentChunks: chunks(x: 10...14, y: -161 ... -160))
        let style = try XCTUnwrap(BackgroundPattern.styleIndex(forBiome: StreamedWorldGenerator.bandNames[2]))
        XCTAssertEqual(source, .uniform(style: style))
    }

    func testCaveSourceIsUniformForRosterBiomesAndNoneOtherwise() {
        for (index, name) in BackgroundPattern.biomeNames.enumerated() {
            XCTAssertEqual(BackgroundBiomeSource.cave(name), .uniform(style: UInt8(index)), name)
        }
        for name in ["surface", "sanctuary", "", "coal works", "Nope"] {
            XCTAssertEqual(BackgroundBiomeSource.cave(name), .none, name)
        }
    }

    func testEveryStreamedBandNameHasAStyle() throws {
        XCTAssertEqual(StreamedWorldGenerator.bandNames.count, StreamedWorldGenerator.bandCount)
        for name in StreamedWorldGenerator.bandNames {
            XCTAssertNotNil(BackgroundPattern.styleIndex(forBiome: name), name)
        }
        let columns = try boundaryColumns()
        XCTAssertEqual(columns.bandStyle.count, StreamedWorldGenerator.bandCount)
        XCTAssertFalse(columns.bandStyle.contains(BackgroundPattern.legacyStyleIndex))
    }
}
