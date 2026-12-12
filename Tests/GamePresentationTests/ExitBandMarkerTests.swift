import XCTest
@testable import GamePresentation
import SimulationCore

/// Exit band marker: a dotted line on the exit boundary row, composited after
/// lighting and under the UI, projected like the blast flash.
final class ExitBandMarkerTests: XCTestCase {

    private let background: [UInt8] = [60, 70, 80, 255]
    private let material: [UInt8] = [150, 90, 40, 255]
    private let markerColor: [UInt8] = [ExitBandMarker.color.r, ExitBandMarker.color.g, ExitBandMarker.color.b, 255]

    private func makeViewport() throws -> FixtureViewport {
        try XCTUnwrap(FixtureViewport(
            drawableWidth: 160, drawableHeight: 160, center: CellPosition(x: 0, y: 0), longEdgeCells: 16
        ))
    }

    private func makeCamera(_ viewport: FixtureViewport, x: Float, y: Float) -> RenderCamera {
        RenderCamera(
            position: SIMD2<Float>(x, y), columns: viewport.columns, rows: viewport.rows,
            longEdgeCells: FixtureViewport.longEdgeCells
        )
    }

    /// Background everywhere, material on every odd column, no light, optional UI layer.
    private func makeLayers(_ viewport: FixtureViewport, ui: [UInt8]? = nil) -> [LayerOutput] {
        let pixelCount = viewport.columns * viewport.rows
        func fill(_ rgba: [UInt8]) -> LayerOutput {
            LayerOutput(pixels: Array((0..<pixelCount).map { _ in rgba }.joined()))
        }
        let materials = (0..<pixelCount).flatMap { $0 % 2 == 1 ? material : [0, 0, 0, 0] }
        let transparent = fill([0, 0, 0, 0])
        return [
            fill(background),
            LayerOutput(pixels: materials),
            transparent, transparent, transparent,
            transparent,
            LayerOutput(pixels: ui ?? [UInt8](repeating: 0, count: pixelCount * 4))
        ]
    }

    private func makeFrame(tick: UInt64, row: Int?, flash: [CellPosition] = []) -> RenderFrame {
        RenderFrame(
            materialDirtyRects: [],
            creatures: [],
            particleEmitters: [],
            lightSources: [],
            camera: CameraData(targetCenter: .zero),
            tick: tick,
            blastFlash: BlastFlash(cells: flash, tick: tick),
            exitBoundaryRow: row
        )
    }

    private func pixel(_ rgba: [UInt8], _ viewport: FixtureViewport, x: Int, y: Int) -> [UInt8] {
        let index = (y * viewport.columns + x) * 4
        return Array(rgba[index..<index + 4])
    }

    func testIsDashPatternAcrossNegativeWorldX() {
        XCTAssertEqual((-8..<8).map { ExitBandMarker.isDash(worldX: $0, tick: 0) },
                       (0..<4).flatMap { _ in [true, true, false, false] })
        XCTAssertEqual(ExitBandMarker.isDash(worldX: -1, tick: 0), false)
        XCTAssertEqual(ExitBandMarker.isDash(worldX: -1, tick: ExitBandMarker.stepTicks), true,
                       "One step shifts the pattern one cell")
        XCTAssertEqual(ExitBandMarker.isDash(worldX: -1, tick: ExitBandMarker.stepTicks - 1), false)
    }

    func testMarkerOnlyOnBoundaryScreenRowAndGapsKeepCells() throws {
        let viewport = try makeViewport()
        let layers = makeLayers(viewport)
        let boundaryRow = -32
        let camera = makeCamera(viewport, x: -5, y: -30)
        let tick: UInt64 = 40
        let expectedRow = viewport.rows / 2 - 1 - boundaryRow + -30
        XCTAssertEqual(ExitBandMarker.screenRow(boundaryRow: boundaryRow, cameraY: -30, rows: viewport.rows), expectedRow)

        let base = RenderGraph.composite(layers, viewport: viewport, frame: makeFrame(tick: tick, row: nil), camera: camera)
        let marked = RenderGraph.composite(layers, viewport: viewport, frame: makeFrame(tick: tick, row: boundaryRow), camera: camera)

        var dashCount = 0
        var dashOverMaterial = 0
        var gapOverMaterial = 0
        for y in 0..<viewport.rows {
            for x in 0..<viewport.columns {
                let got = pixel(marked, viewport, x: x, y: y)
                let under = pixel(base, viewport, x: x, y: y)
                let worldX = x - 5 - viewport.columns / 2
                if y == expectedRow, ExitBandMarker.isDash(worldX: worldX, tick: tick) {
                    XCTAssertEqual(got, markerColor, "dash at (\(x), \(y))")
                    dashCount += 1
                    if under == material { dashOverMaterial += 1 }
                } else {
                    XCTAssertEqual(got, under, "untouched at (\(x), \(y))")
                    if y == expectedRow, under == material { gapOverMaterial += 1 }
                }
            }
        }
        XCTAssertEqual(dashCount, viewport.columns / ExitBandMarker.period * ExitBandMarker.dashLength)
        XCTAssertGreaterThan(dashOverMaterial, 0, "Dashes draw over material cells")
        XCTAssertGreaterThan(gapOverMaterial, 0, "Gap cells keep the material colour")
    }

    func testOffscreenOrNilRowIsByteIdentical() throws {
        let viewport = try makeViewport()
        let layers = makeLayers(viewport)
        let camera = makeCamera(viewport, x: 3, y: -30)
        let base = RenderGraph.composite(layers, viewport: viewport, frame: makeFrame(tick: 9, row: nil), camera: camera)

        // Rows just past the top and bottom screen rows, and far away.
        let topRow = viewport.rows / 2 - 1 + -30
        let bottomRow = topRow - (viewport.rows - 1)
        XCTAssertEqual(ExitBandMarker.screenRow(boundaryRow: topRow, cameraY: -30, rows: viewport.rows), 0)
        XCTAssertEqual(ExitBandMarker.screenRow(boundaryRow: bottomRow, cameraY: -30, rows: viewport.rows), viewport.rows - 1)
        for row in [topRow + 1, bottomRow - 1, 1000, -1000] {
            XCTAssertNil(ExitBandMarker.screenRow(boundaryRow: row, cameraY: -30, rows: viewport.rows))
            let marked = RenderGraph.composite(layers, viewport: viewport, frame: makeFrame(tick: 9, row: row), camera: camera)
            XCTAssertEqual(marked, base, "row \(row) is off-screen")
        }

        var buffer = base
        ExitBandMarker.draw(into: &buffer, columns: viewport.columns, rows: viewport.rows,
                            boundaryRow: nil, tick: 9, cameraX: 3, cameraY: -30)
        XCTAssertEqual(buffer, base)
    }

    func testAmbientOnlyLitFrameKeepsFixedColor() throws {
        let viewport = try makeViewport()
        let layers = makeLayers(viewport)
        let camera = makeCamera(viewport, x: 0, y: 0)
        let boundaryRow = -2
        let screenRow = try XCTUnwrap(ExitBandMarker.screenRow(boundaryRow: boundaryRow, cameraY: 0, rows: viewport.rows))
        let lighting = CompositeLighting.lit(ambient: 0.15)

        let litBase = RenderGraph.composite(layers, viewport: viewport, frame: makeFrame(tick: 0, row: nil),
                                            camera: camera, lighting: lighting)
        let litMarked = RenderGraph.composite(layers, viewport: viewport, frame: makeFrame(tick: 0, row: boundaryRow),
                                              camera: camera, lighting: lighting)

        var dashes = 0
        for x in 0..<viewport.columns {
            let worldX = x - viewport.columns / 2
            if ExitBandMarker.isDash(worldX: worldX, tick: 0) {
                XCTAssertEqual(pixel(litMarked, viewport, x: x, y: screenRow), markerColor, "lighting does not dim dashes")
                dashes += 1
            } else {
                let gap = pixel(litMarked, viewport, x: x, y: screenRow)
                XCTAssertEqual(gap, pixel(litBase, viewport, x: x, y: screenRow))
                XCTAssertLessThan(gap[0], background[0], "gap cells stay lit like the scene")
            }
        }
        XCTAssertGreaterThan(dashes, 0)
    }

    func testSameTickIdenticalAndOneStepApartDiffers() throws {
        let viewport = try makeViewport()
        let layers = makeLayers(viewport)
        let camera = makeCamera(viewport, x: -7, y: 4)
        func render(_ tick: UInt64) -> [UInt8] {
            RenderGraph.composite(layers, viewport: viewport, frame: makeFrame(tick: tick, row: 3), camera: camera)
        }
        let start: UInt64 = 16
        XCTAssertEqual(render(start), render(start), "same tick, same pixels")
        XCTAssertEqual(render(start), render(start + ExitBandMarker.stepTicks - 1), "no change within one step")
        XCTAssertNotEqual(render(start), render(start + ExitBandMarker.stepTicks), "one step moves the pattern")
        XCTAssertEqual(render(start), render(start + ExitBandMarker.stepTicks * UInt64(ExitBandMarker.period)),
                       "the pattern repeats after one period of steps")
    }

    func testUILayerWinsOverMarker() throws {
        let viewport = try makeViewport()
        let boundaryRow = 1
        let screenRow = try XCTUnwrap(ExitBandMarker.screenRow(boundaryRow: boundaryRow, cameraY: 0, rows: viewport.rows))
        let dashColumn = try XCTUnwrap((0..<viewport.columns).first {
            ExitBandMarker.isDash(worldX: $0 - viewport.columns / 2, tick: 0)
        })
        let uiColor: [UInt8] = [10, 200, 30, 255]
        var ui = [UInt8](repeating: 0, count: viewport.columns * viewport.rows * 4)
        let index = (screenRow * viewport.columns + dashColumn) * 4
        ui.replaceSubrange(index..<index + 4, with: uiColor)

        let composite = RenderGraph.composite(makeLayers(viewport, ui: ui), viewport: viewport,
                                              frame: makeFrame(tick: 0, row: boundaryRow),
                                              camera: makeCamera(viewport, x: 0, y: 0), lighting: .lit(ambient: 0.15))
        XCTAssertEqual(pixel(composite, viewport, x: dashColumn, y: screenRow), uiColor)
        XCTAssertEqual(pixel(composite, viewport, x: dashColumn + 1, y: screenRow), markerColor)
    }

    /// The marker lands on the pixel the blast flash projects the same world
    /// cell to, for fractional and negative cameras.
    func testFractionalCameraRoundsLikeBlastFlash() throws {
        let viewport = try makeViewport()
        let layers = makeLayers(viewport)
        let cell = CellPosition(x: -6, y: -3)
        let tick: UInt64 = 24
        let cameras: [(Float, Float)] = [(-2.5, 0.5), (-0.5, -0.5), (-3.5, -2.5), (1.5, -1.5)]
        for (cameraX, cameraY) in cameras {
            let camera = makeCamera(viewport, x: cameraX, y: cameraY)
            let base = RenderGraph.composite(layers, viewport: viewport, frame: makeFrame(tick: tick, row: nil), camera: camera)
            let flashed = RenderGraph.composite(layers, viewport: viewport, frame: makeFrame(tick: tick, row: nil, flash: [cell]),
                                                camera: camera)
            let changed = (0..<viewport.columns * viewport.rows).filter {
                flashed[$0 * 4..<$0 * 4 + 4] != base[$0 * 4..<$0 * 4 + 4]
            }
            XCTAssertEqual(changed.count, 1, "camera (\(cameraX), \(cameraY))")
            let flashPixel = try XCTUnwrap(changed.first)
            let flashX = flashPixel % viewport.columns
            let flashY = flashPixel / viewport.columns

            let marked = RenderGraph.composite(layers, viewport: viewport, frame: makeFrame(tick: tick, row: cell.y), camera: camera)
            for y in 0..<viewport.rows {
                for x in 0..<viewport.columns {
                    let isDash = y == flashY && ExitBandMarker.isDash(worldX: cell.x + x - flashX, tick: tick)
                    XCTAssertEqual(pixel(marked, viewport, x: x, y: y) == markerColor, isDash,
                                   "camera (\(cameraX), \(cameraY)) pixel (\(x), \(y))")
                }
            }
        }
    }

    func testNilCameraSkipsMarker() throws {
        let viewport = try makeViewport()
        let layers = makeLayers(viewport)
        let base = RenderGraph.composite(layers, viewport: viewport, frame: makeFrame(tick: 0, row: nil), camera: nil)
        let marked = RenderGraph.composite(layers, viewport: viewport, frame: makeFrame(tick: 0, row: 0), camera: nil)
        XCTAssertEqual(marked, base)
        XCTAssertFalse(marked.isEmpty)
    }
}
