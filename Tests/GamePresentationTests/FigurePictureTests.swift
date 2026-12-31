import XCTest
@testable import GamePresentation
@testable import SimulationCore

/// The exit dashes and opaque cells a figure's picture gives way to, inside the
/// grid and where the picture hangs over its edge.
final class FigurePictureTests: XCTestCase {
    private static let columns = 40
    private static let rows = 30
    private static let camera = CellPosition(x: -30, y: -85)
    /// Lower left cells that put the picture inside the grid, over its top left
    /// corner, over its bottom right corner and outside it.
    private static let origins = [
        CellPosition(x: -40, y: -90), CellPosition(x: -55, y: -78),
        CellPosition(x: -18, y: -106), CellPosition(x: 200, y: -90),
    ]

    func testExitDashesEmptyTheCellsTheMarkerDraws() {
        for origin in Self.origins {
            for tick in [0, 8, 24] as [UInt64] {
                for boundaryRow in [-88, -80, -95] {
                    var marker = [UInt8](repeating: 0, count: Self.columns * Self.rows * 4)
                    ExitBandMarker.draw(into: &marker, columns: Self.columns, rows: Self.rows, boundaryRow: boundaryRow,
                                        tick: tick, cameraX: Self.camera.x, cameraY: Self.camera.y)
                    var picture = fullPicture(at: origin)
                    let expected = hidingMarkedCells(of: marker, in: picture)
                    let row = ExitBandMarker.screenRow(boundaryRow: boundaryRow, cameraY: Self.camera.y, rows: Self.rows)
                    picture.hideExitDashes(row: row!, leftWorldX: Self.camera.x - Self.columns / 2, tick: tick)
                    XCTAssertEqual(picture.pixels, expected.pixels, "\(origin), row \(boundaryRow), tick \(tick)")
                }
            }
        }
        var inside = fullPicture(at: Self.origins[0])
        inside.hideExitDashes(row: 15, leftWorldX: -50, tick: 0)
        XCTAssertEqual(emptyTexels(of: inside), 8 * 16, "half of the 16 cells in the row")
    }

    func testOnlyOpaqueCellsOfALayerEmptyThePicture() {
        var pixels = [UInt8](repeating: 0, count: Self.columns * Self.rows * 4)
        for cell in 0..<Self.columns * Self.rows {
            pixels[4 * cell + 3] = [255, 0, 254, 128, 1][cell % 5]
        }
        let layer = LayerOutput(pixels: pixels)
        for origin in Self.origins {
            var picture = fullPicture(at: origin)
            let expected = hidingMarkedCells(of: pixels, in: picture)
            picture.hideOpaqueCells(of: layer)
            XCTAssertEqual(picture.pixels, expected.pixels, "\(origin)")
        }
        var outside = fullPicture(at: Self.origins[3])
        outside.hideOpaqueCells(of: LayerOutput(pixels: [UInt8](repeating: 255, count: pixels.count)))
        XCTAssertEqual(emptyTexels(of: outside), 0, "no cell of the grid is in front of it")
    }

    // MARK: - Helpers

    private func fullPicture(at origin: CellPosition) -> FigurePicture {
        var picture = FigurePicture()
        for byte in picture.pixels.indices { picture.pixels[byte] = 255 }
        picture.place(at: origin, cameraX: Self.camera.x, cameraY: Self.camera.y,
                      columns: Self.columns, rows: Self.rows)
        return picture
    }

    /// `picture` with every grid cell hidden that has alpha 255 in `cells`.
    private func hidingMarkedCells(of cells: [UInt8], in picture: FigurePicture) -> FigurePicture {
        var hidden = picture
        for cell in 0..<Self.columns * Self.rows where cells[4 * cell + 3] == 255 {
            hidden.hide(column: cell % Self.columns, row: cell / Self.columns)
        }
        return hidden
    }

    private func emptyTexels(of picture: FigurePicture) -> Int {
        stride(from: 3, to: picture.pixels.count, by: 4).filter { picture.pixels[$0] == 0 }.count
    }
}
