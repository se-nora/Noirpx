import WorldTestSupport
import XCTest
import GamePresentation
import SimulationCore

/// The camera over `StreamedWorld.worldCells`: negative y, the default view
/// and the streamed focus.
final class StreamedViewportTests: XCTestCase {

    private var bounds: FixtureViewport.CellRange {
        let cells = StreamedWorld.worldCells
        return FixtureViewport.CellRange(x: cells.minX...cells.maxX, y: cells.minY...cells.maxY)
    }

    private func viewport(_ width: Double, _ height: Double, center: CellPosition) throws -> FixtureViewport {
        try XCTUnwrap(FixtureViewport(
            drawableWidth: width, drawableHeight: height, center: center, worldBounds: bounds))
    }

    private let sampleXs = [0, 100, 212, 213, 214, 8_000, 8_030, 16_169, 16_170, 16_171, 16_383]
    private let sampleYs = [-1, -120, -212, -213, -214, -10_000, -32_553, -32_554, -32_555, -32_768]

    func testViewEdgeConstantMatches() {
        XCTAssertEqual(StreamedRun.viewEdgeCells, FixtureViewport.longEdgeCells)
    }

    func testFocusMatchesSquareFixtureViewportClamp() throws {
        for x in sampleXs {
            for y in sampleYs {
                let center = CellPosition(x: x, y: y)
                let square = try viewport(427, 427, center: center)
                XCTAssertEqual(StreamedRun.focus(forCameraCenter: center), square.center,
                               "center (\(x), \(y))")
            }
        }
    }

    func testSpawnRowClampsToTopEdge() throws {
        var camera = StreamedRunCamera()
        let run = try StreamedRun(seed: DailyWorld.seed) { camera.residency(focus: $0) }
        let view = try viewport(1920, 1080, center: run.character.cameraCenter)
        XCTAssertEqual(view.rows, 240)
        XCTAssertEqual(view.center.y, -120)
        XCTAssertEqual(view.visibleCellRange.y.upperBound, -1)
        XCTAssertGreaterThanOrEqual(view.visibleCellRange.y.lowerBound, StreamedWorld.worldCells.minY)
        XCTAssertEqual(view.visibleChunks.y.upperBound, -1)
        // The spawn view lies in resident chunks.
        XCTAssertTrue(Set(view.visibleChunks.positions).isSubset(of: run.residentChunks))
    }

    func testDepthCentersOnCharacter() throws {
        var camera = StreamedRunCamera()
        let run = try StreamedRun(seed: DailyWorld.seed, start: .corridor(depth: 2_048)) { camera.residency(focus: $0) }
        let center = run.character.cameraCenter
        let view = try viewport(1920, 1080, center: center)
        XCTAssertEqual(view.center, center)
        XCTAssertEqual(run.focus, center)
        XCTAssertTrue(Set(view.visibleChunks.positions).isSubset(of: run.residentChunks))
    }

    func testVisibleChunksFloorDivideNegativeY() throws {
        // 427x427 clamped into the top-left corner: cells x 0...426, y -427...-1.
        let corner = try viewport(427, 427, center: CellPosition(x: 0, y: 0))
        XCTAssertEqual(corner.center, CellPosition(x: 213, y: -213))
        XCTAssertEqual(corner.visibleChunks, ChunkRegion(x: 0...6, y: -7 ... -1))

        // Bottom-right corner: cells x 15957...16383, y -32768...-32342.
        let far = try viewport(427, 427, center: CellPosition(x: 16_383, y: -32_768))
        XCTAssertEqual(far.visibleChunks, ChunkRegion(x: 249...255, y: -512 ... -506))

        // Interior view with negative y: cells y -2262...-1836 (floor division).
        let interior = try viewport(427, 427, center: CellPosition(x: 5_000, y: -2_048))
        XCTAssertEqual(interior.visibleCellRange.y, (-2_048 + 213 - 427)...(-2_048 + 212))
        XCTAssertEqual(interior.visibleChunks.y, -36 ... -29)
    }

    func testViewInsideVisibleRadiusOfFocus() throws {
        let drawables: [(Double, Double)] = [
            (1920, 1080), (1080, 1920), (427, 427), (2048, 1536), (1170, 2532),
        ]
        let offsets = [(0, 0), (16, 16), (-16, 16), (16, -16), (-16, -16), (16, 0), (0, -16)]
        var widestLagGap = 0
        for (width, height) in drawables {
            for x in sampleXs {
                for y in sampleYs {
                    let target = CellPosition(x: x, y: y)
                    let focus = StreamedRun.focus(forCameraCenter: target)
                    let tight = try viewport(width, height, center: target)
                    let inner = StreamedWorld.chunkWindow(around: focus, radius: StreamedWorld.visibleRadius)
                    let visible = StreamedRunCamera.visibleChunks(focus: focus)
                    for chunk in tight.visibleChunks.positions {
                        XCTAssertTrue(inner.x.contains(chunk.x) && inner.y.contains(chunk.y),
                                      "\(width)x\(height) target (\(x), \(y)) chunk \(chunk)")
                    }
                    // The camera lags the character by up to 16 cells.
                    let wider = StreamedWorld.chunkWindow(around: focus, radius: StreamedWorld.visibleRadius + 1)
                    for (dx, dy) in offsets {
                        let lagged = try viewport(width, height, center: CellPosition(x: x + dx, y: y + dy))
                        for chunk in lagged.visibleChunks.positions {
                            widestLagGap = max(widestLagGap, StreamedWorld.chunkGap(chunk, to: visible))
                            XCTAssertTrue(wider.x.contains(chunk.x) && wider.y.contains(chunk.y),
                                          "\(width)x\(height) target (\(x), \(y)) lag (\(dx), \(dy)) chunk \(chunk)")
                        }
                    }
                }
            }
        }
        // The lag reaches one chunk past the visible range a streamed run
        // streams around, inside the band it loads.
        XCTAssertEqual(widestLagGap, 1)
        XCTAssertLessThanOrEqual(widestLagGap, StreamedWorld.priorityLoadGap)
    }
}
