import XCTest
@testable import GamePresentation
@testable import SimulationCore

final class UnloadedChunkFillTests: XCTestCase {

    private let background: [UInt8] = [0x0f, 0x14, 0x1f, 0xff]

    private func makePixels(columns: Int, rows: Int) -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: columns * rows * 4)
        for p in 0..<(columns * rows) {
            pixels.replaceSubrange(p * 4..<p * 4 + 4, with: background)
        }
        return pixels
    }

    private func isFill(_ pixels: [UInt8], at index: Int) -> Bool {
        let f = UnloadedChunkFill.rgba
        return pixels[index * 4] == f.0 && pixels[index * 4 + 1] == f.1
            && pixels[index * 4 + 2] == f.2 && pixels[index * 4 + 3] == f.3
    }

    /// Fill covers exactly the projected rect of a negative chunk, row 0 = top.
    func testFillCoversExactlyProjectedRectOfNegativeChunk() {
        let columns = 509
        let rows = 287
        let cameraX = 8_200
        let cameraY = -2_500
        // Chunk (128, -40) spans cells x 8192...8255, y -2560...-2497.
        var pixels = makePixels(columns: columns, rows: rows)
        UnloadedChunkFill.apply(
            to: &pixels, columns: columns, rows: rows,
            cameraX: cameraX, cameraY: cameraY,
            chunks: [ChunkPosition(x: 128, y: -40)])

        // Column of cell x: x - camX + columns/2; row of cell y: rows/2 - 1 - y + camY.
        let left = 8_192 - cameraX + columns / 2
        let top = rows / 2 - 1 - (-2_497) + cameraY
        XCTAssertEqual(left, 246)
        XCTAssertEqual(top, 139)
        var filled = 0
        for row in 0..<rows {
            for column in 0..<columns {
                let inside = (left..<left + 64).contains(column) && (top..<top + 64).contains(row)
                let index = row * columns + column
                XCTAssertEqual(isFill(pixels, at: index), inside, "pixel (\(column), \(row))")
                if inside {
                    filled += 1
                } else {
                    XCTAssertEqual(Array(pixels[index * 4..<index * 4 + 4]), background)
                }
            }
        }
        XCTAssertEqual(filled, 64 * 64)
    }

    /// Chunks straddling the viewport edges are clipped, not wrapped.
    func testFillClipsAtViewportEdges() {
        let columns = 100
        let rows = 80
        var pixels = makePixels(columns: columns, rows: rows)
        UnloadedChunkFill.apply(
            to: &pixels, columns: columns, rows: rows, cameraX: 0, cameraY: 0,
            chunks: [ChunkPosition(x: -1, y: -1), ChunkPosition(x: 0, y: 0)])

        // (-1,-1): dstX = -64 + 50 = -14 -> columns 0..<50; dstY = 40 + 64 - 64 = 40 -> rows 40..<80.
        // (0,0): dstX = 50 -> columns 50..<100; dstY = 40 - 64 = -24 -> rows 0..<40.
        for row in 0..<rows {
            for column in 0..<columns {
                let first = column < 50 && row >= 40
                let second = column >= 50 && row < 40
                XCTAssertEqual(isFill(pixels, at: row * columns + column), first || second,
                               "pixel (\(column), \(row))")
            }
        }
    }

    func testChunkOutsideViewportAndEmptySetChangeNothing() {
        let columns = 64
        let rows = 64
        let pristine = makePixels(columns: columns, rows: rows)
        var pixels = pristine
        UnloadedChunkFill.apply(
            to: &pixels, columns: columns, rows: rows, cameraX: 0, cameraY: 0,
            chunks: [ChunkPosition(x: 40, y: -100), ChunkPosition(x: -40, y: 100)])
        XCTAssertEqual(pixels, pristine)
        UnloadedChunkFill.apply(
            to: &pixels, columns: columns, rows: rows, cameraX: 0, cameraY: 0, chunks: [])
        XCTAssertEqual(pixels, pristine)
    }

    func testFillColorDiffersFromBackgroundAndEveryMaterialColor() {
        let fill = UnloadedChunkFill.rgba
        XCTAssertEqual(fill.3, 0xff)
        XCTAssertNotEqual([fill.0, fill.1, fill.2, fill.3], background)
        // The fill's R and B bytes are equal, so the packed value is the same
        // under either channel order of `materialColor`.
        XCTAssertEqual(fill.0, fill.2)
        let packed = UInt32(fill.3) << 24 | UInt32(fill.2) << 16 | UInt32(fill.1) << 8 | UInt32(fill.0)
        for material in Material.allCases {
            XCTAssertNotEqual(FixturePixels.materialColor(material), packed, "\(material)")
        }
    }

    // MARK: - unloadedChunks

    /// Streamed world: x 0...16383, y -32768...-1 (chunk rows -512...-1).
    private static let streamedBounds = FixtureViewport.CellRange(x: 0...16_383, y: (-32_768)...(-1))

    /// 1018x574 is scale 2.0 with no letterbox, so a 56 px top inset lets the
    /// view run 28 rows above the world, into chunk row 0.
    private func makeTopViewport(worldBounds: FixtureViewport.CellRange?) throws -> FixtureViewport {
        try XCTUnwrap(FixtureViewport(drawableWidth: 1018, drawableHeight: 574,
                                      center: CellPosition(x: 8_192, y: 0),
                                      worldBounds: worldBounds,
                                      safeAreaInsets: FixtureViewport.Insets(top: 56)))
    }

    private func inWorldVisibleChunks(_ viewport: FixtureViewport) -> Set<ChunkPosition> {
        Set(viewport.visibleChunks.positions.filter { $0.y <= -1 })
    }

    func testUnloadedChunksExcludeBandAboveStreamedWorld() throws {
        let viewport = try makeTopViewport(worldBounds: Self.streamedBounds)
        XCTAssertTrue(viewport.visibleChunks.positions.contains { $0.y == 0 },
                      "precondition: the band above the world reaches chunk row 0")
        let unloaded = UnloadedChunkFill.unloadedChunks(viewport: viewport,
                                                        worldBounds: Self.streamedBounds,
                                                        residentChunks: inWorldVisibleChunks(viewport))
        XCTAssertTrue(unloaded.isEmpty, "\(unloaded)")
        XCTAssertFalse(unloaded.contains { $0.y >= 0 })
    }

    func testUnloadedChunksReportNonResidentChunkInsideWorld() throws {
        let viewport = try makeTopViewport(worldBounds: Self.streamedBounds)
        var resident = inWorldVisibleChunks(viewport)
        let missing = ChunkPosition(x: 128, y: -1)
        XCTAssertNotNil(resident.remove(missing))
        let unloaded = UnloadedChunkFill.unloadedChunks(viewport: viewport,
                                                        worldBounds: Self.streamedBounds,
                                                        residentChunks: resident)
        XCTAssertEqual(unloaded, [missing])
    }

    func testUnloadedChunksWithoutBoundsUseFullVisibleRegion() throws {
        let viewport = try makeTopViewport(worldBounds: Self.streamedBounds)
        let resident = inWorldVisibleChunks(viewport)
        let unloaded = UnloadedChunkFill.unloadedChunks(viewport: viewport,
                                                        worldBounds: nil,
                                                        residentChunks: resident)
        let expected = Set(viewport.visibleChunks.positions).subtracting(resident)
        XCTAssertEqual(unloaded, expected)
        XCTAssertFalse(unloaded.isEmpty)
        XCTAssertTrue(unloaded.allSatisfy { $0.y == 0 }, "\(unloaded)")
    }

    func testUnloadedChunksEmptyWhenClipIsEmpty() throws {
        let viewport = try makeTopViewport(worldBounds: nil)
        let disjoint = FixtureViewport.CellRange(x: 100_000...100_063, y: 100_000...100_063)
        XCTAssertNil(viewport.visibleChunks(clippedTo: disjoint))
        let unloaded = UnloadedChunkFill.unloadedChunks(viewport: viewport,
                                                        worldBounds: disjoint,
                                                        residentChunks: [])
        XCTAssertEqual(unloaded, [])
    }
}
