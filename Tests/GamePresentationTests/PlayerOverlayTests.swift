import XCTest
@testable import GamePresentation
@testable import SimulationCore

final class PlayerOverlayTests: XCTestCase {
    private let black = UInt32(0xff000000).littleEndian
    private let white = UInt32(0xffffffff).littleEndian
    /// Any bright scene colour.
    private let bright = UInt32(0xffa0f0c0).littleEndian
    private let player = CellPosition(x: -2, y: -1)

    func testMarkCellsPerMaterialAndBurningState() {
        func count(_ material: Material, isBurning: Bool) -> Int {
            var count = 0
            for y in (player.y - 2)..<(player.y + FixtureCharacter.height + 2) {
                for x in (player.x - 2)..<(player.x + FixtureCharacter.width + 2)
                where PlayerOverlay.isMarkCell(material: material, isBurning: isBurning,
                                               worldX: x, worldY: y, player: player) {
                    count += 1
                }
            }
            return count
        }
        for material in Material.allCases {
            let expected: (burning: Int, cold: Int)
            switch material {
            case .fire: expected = (112, 112)
            case .oil: expected = (112, 0)
            case .pitch: expected = (158, 0)
            default: expected = (0, 0)
            }
            XCTAssertEqual(count(material, isBurning: true), expected.burning, "burning \(material)")
            XCTAssertEqual(count(material, isBurning: false), expected.cold, "cold \(material)")
        }

        func isPitchMark(_ x: Int, _ y: Int) -> Bool {
            PlayerOverlay.isMarkCell(material: .pitch, isBurning: true, worldX: x, worldY: y, player: player)
        }
        for (x, y) in [(-3, -2), (5, -2), (-3, 15), (5, 15)] {
            XCTAssertFalse(isPitchMark(x, y), "corner (\(x), \(y))")
        }
        for (x, y) in [(-3, 3), (5, 3), (0, -2), (0, 15)] {
            XCTAssertTrue(isPitchMark(x, y), "edge (\(x), \(y))")
        }
    }

    func testOriginRoundsTheCameraTarget() {
        XCTAssertEqual(PlayerOverlay.origin(cameraTarget: SIMD2(0, 3)), CellPosition(x: -3, y: -5))
        XCTAssertEqual(PlayerOverlay.origin(cameraTarget: SIMD2(0.5, 2.5)), CellPosition(x: -2, y: -5))
        XCTAssertEqual(PlayerOverlay.origin(cameraTarget: SIMD2(-0.5, -2.5)), CellPosition(x: -4, y: -11))
        for position in [player, CellPosition(x: 17, y: 40), CellPosition(x: -31, y: -8)] {
            let center = FixtureCharacter(position: position).cameraCenter
            XCTAssertEqual(PlayerOverlay.origin(cameraTarget: SIMD2(Float(center.x), Float(center.y))), position)
        }
    }

    func testMarksContrastWithUnmarkedNeighbors() {
        func centerColor(surround: UInt32) -> UInt32 {
            var pixels = [UInt32](repeating: surround, count: 9)
            drawMarks([.init(index: 4, parity: 0)], into: &pixels, width: 3, height: 3)
            return pixels[4]
        }
        XCTAssertEqual(centerColor(surround: white), black)
        XCTAssertEqual(centerColor(surround: black), white)

        for ends in [(black, white), (white, black)] {
            var pixels = [ends.0, bright, ends.1]
            drawMarks([.init(index: 1, parity: 0)], into: &pixels, width: 3, height: 1)
            XCTAssertEqual(pixels, [ends.0, white, ends.1], "a tie gives white")
        }
    }

    func testEnclosedMarkFollowsParity() {
        for (parity, expected) in [(0, black), (1, white)] {
            var pixels = [UInt32](repeating: white, count: 9)
            let marks = [1, 3, 5, 7].map { PlayerOverlay.Mark(index: $0, parity: 1 - parity) }
                + [PlayerOverlay.Mark(index: 4, parity: parity)]
            drawMarks(marks, into: &pixels, width: 3, height: 3)
            XCTAssertEqual(pixels[4], expected, "parity \(parity)")

            var single = [bright]
            drawMarks([.init(index: 0, parity: parity)], into: &single, width: 1, height: 1)
            XCTAssertEqual(single, [expected], "1x1 parity \(parity)")
        }
    }

    func testMarkOrderDoesNotMatter() {
        let marks = [0, 1, 5, 6, 7, 11, 13].map { PlayerOverlay.Mark(index: $0, parity: $0 & 1) }
        let background = (0..<16).map { $0 % 3 == 0 ? black : bright }
        var forward = background
        drawMarks(marks, into: &forward, width: 4, height: 4)
        var reversed = background
        drawMarks(marks.reversed(), into: &reversed, width: 4, height: 4)
        XCTAssertEqual(forward, reversed)
        XCTAssertNotEqual(forward, background)
    }

    /// Pixels 2 and 3 are consecutive in memory but on different rows: a black
    /// one counted as a neighbor would tie and turn the mark white.
    func testMarksIgnoreTheAdjacentPixelOnAnotherRow() {
        for (mark, other) in [(2, 3), (3, 2)] {
            var pixels = [UInt32](repeating: white, count: 9)
            pixels[other] = black
            drawMarks([.init(index: mark, parity: 1)], into: &pixels, width: 3, height: 3)
            XCTAssertEqual(pixels[mark], black, "mark at \(mark)")
        }
    }

    /// A neighbour in the player's box counts as the robe that covers it, not
    /// as the scene colour the cell buffer holds there.
    func testNeighborsInThePlayersBoxCountAsHerRobe() {
        // 11 x 20 pixels: the box is columns 2...8 and rows 2...17.
        let boxed = CellPosition(x: 10, y: 20)
        let camera = FixtureCharacter(position: boxed).cameraCenter
        let width = 11, height = 20
        func color(x: Int, y: Int, player: CellPosition, surround: UInt32) -> UInt32 {
            var pixels = [UInt32](repeating: surround, count: width * height)
            PlayerOverlay.drawMarks([.init(index: y * width + x, parity: 0)], player: player, cameraX: camera.x,
                                    cameraY: camera.y, into: &pixels, width: width, height: height)
            return pixels[y * width + x]
        }
        for (x, y) in [(3, 3), (7, 3), (5, 9), (3, 16), (7, 16)] {
            XCTAssertEqual(color(x: x, y: y, player: boxed, surround: bright), white, "inside at \(x), \(y)")
            XCTAssertEqual(color(x: x, y: y, player: CellPosition(x: 100, y: 100), surround: bright), black,
                           "box elsewhere at \(x), \(y)")
        }
        // Outside the box with one neighbour in it, on each side: that one is
        // the robe, the bright others decide for black.
        for (x, y) in [(1, 9), (9, 9), (5, 1), (5, 18)] {
            XCTAssertEqual(color(x: x, y: y, player: boxed, surround: bright), black, "beside at \(x), \(y)")
            XCTAssertEqual(color(x: x, y: y, player: boxed, surround: black), white, "beside at \(x), \(y)")
        }
        // The same with only the neighbour in the box left unmarked.
        for (x, y, inside) in [(1, 9, 1), (9, 9, -1), (5, 1, width), (5, 18, -width)] {
            let mark = y * width + x
            let others = [-1, 1, -width, width].filter { $0 != inside }
                .map { PlayerOverlay.Mark(index: mark + $0, parity: 0) }
            var pixels = [UInt32](repeating: bright, count: width * height)
            PlayerOverlay.drawMarks(others + [.init(index: mark, parity: 0)], player: boxed, cameraX: camera.x,
                                    cameraY: camera.y, into: &pixels, width: width, height: height)
            XCTAssertEqual(pixels[mark], white, "robe beside \(x), \(y)")
        }
    }

    func testRobeToneIsAToneOfTheWitch() {
        var layer = WitchLayer()
        layer.draw(RenderWitch(WitchBody(at: player)), cameraX: 0, cameraY: 3, columns: 16, rows: 16)
        let texels = (0..<layer.pixels.count / 4).map { FixturePixels.loadRGBA(layer.pixels, pixel: $0) }
        XCTAssertGreaterThan(texels.filter { $0 == PlayerOverlay.robeTone }.count, 16)
    }

    /// Every path shows the scene in the player's box, the same marks, and the
    /// same witch with holes at the marks. With an offset the camera looks
    /// elsewhere, and the marks stay with the player.
    func testEveryPathDrawsTheSameWitchAndMarks() throws {
        for cameraOffset in [0, 20] {
            try assertPathsAgree(cameraOffset: cameraOffset)
        }
    }

    private func assertPathsAgree(cameraOffset: Int) throws {
        let marked = [CellPosition(x: 0, y: 2), CellPosition(x: 1, y: 5), CellPosition(x: 5, y: 3)]
        let acid = CellPosition(x: 0, y: 0)
        let lava = CellPosition(x: 2, y: 6)
        let cells: [(position: CellPosition, material: Material, isBurning: Bool)] = [
            (marked[0], .fire, false), (marked[1], .oil, true), (marked[2], .pitch, true),
            (acid, .acid, false), (lava, .lava, false),
        ]
        let chunkWidth = Simulation.chunkWidth
        var materials = [Material](repeating: .empty, count: chunkWidth * chunkWidth)
        var thermal = [ThermalCellState](repeating: .zero, count: chunkWidth * chunkWidth)
        for cell in cells {
            materials[cell.position.y * chunkWidth + cell.position.x] = cell.material
            thermal[cell.position.y * chunkWidth + cell.position.x].isBurning = cell.isBurning
        }
        let snapshot = SimulationSnapshot(
            tick: 4, seed: 1, randomState: 1,
            chunks: [ChunkSnapshot(position: ChunkPosition(x: 0, y: 0), cells: materials, thermalStates: thermal)],
            blastFlash: BlastFlash(cells: [], tick: 0), projectiles: [], debris: [], rigidBodies: []
        )
        let character = FixtureCharacter(position: player)
        let center = CellPosition(x: character.cameraCenter.x + cameraOffset, y: character.cameraCenter.y)
        let target = SIMD2(Float(center.x), Float(center.y))
        let side = 64
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 640, drawableHeight: 640, center: center,
                                                     longEdgeCells: side))
        XCTAssertEqual(viewport.columns, side)
        XCTAssertEqual(viewport.rows, side)
        let camera = RenderCamera(position: target, columns: side, rows: side, longEdgeCells: side)
        // Without an offset the frame places the player by its camera target.
        let frame = RenderFrame(creatures: [], particleEmitters: [], lightSources: [],
                                camera: CameraData(targetCenter: target, zoom: 1), tick: snapshot.tick,
                                playerPosition: cameraOffset == 0 ? nil : player)

        let direct = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, character: character,
                                             frame: snapshot.tick)
        let framed = FixturePixels.rasterizeFromRenderFrame(renderFrame: frame, viewport: viewport,
                                                            camera: camera, snapshot: snapshot)
        let pass = MaterialPassCPU().execute(viewport: viewport, frame: frame, camera: camera, snapshot: snapshot)
        let layers = RenderGraph.executeHeadless(frame: frame, viewport: viewport, camera: camera, snapshot: snapshot)
        let composite = RenderGraph.composite(layers, viewport: viewport, frame: frame, camera: camera)
        for (name, pixels) in [("framed", framed.pixels), ("material pass", pass), ("composite", composite)] {
            XCTAssertTrue(direct.pixels == pixels, "\(name), offset \(cameraOffset)")
        }
        XCTAssertEqual(direct.renderedChunks, 1)
        XCTAssertEqual(framed.renderedChunks, 1)

        func pixel(at cell: CellPosition) -> Int {
            (side / 2 - 1 - cell.y + center.y) * side + cell.x - center.x + side / 2
        }
        let scene = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, frame: snapshot.tick).pixels
        let marks = Set(marked.map(pixel(at:)))
        for index in 0..<side * side {
            let color = FixturePixels.loadRGBA(direct.pixels, pixel: index)
            if marks.contains(index) {
                XCTAssertTrue([0xff000000, 0xffffffff].contains(color), "mark at \(index), offset \(cameraOffset)")
            } else {
                XCTAssertEqual(color, FixturePixels.loadRGBA(scene, pixel: index),
                               "scene at \(index), offset \(cameraOffset)")
            }
        }
        for cell in [acid, lava] {
            XCTAssertNotEqual(FixturePixels.loadRGBA(scene, pixel: pixel(at: cell)),
                              FixturePixels.loadRGBA(scene, pixel: pixel(at: player)), "\(cell) shows no material")
        }

        let witch = try XCTUnwrap(direct.witch)
        let graph = RenderGraph.witchLayer(layers, viewport: viewport, frame: frame, camera: camera,
                                           snapshot: snapshot, flash: nil)
        for (name, other) in [("framed", try XCTUnwrap(framed.witch)), ("graph", graph)] {
            XCTAssertTrue(witch.pixels == other.pixels, "\(name), offset \(cameraOffset)")
            XCTAssertEqual([witch.column, witch.row], [other.column, other.row], "\(name), offset \(cameraOffset)")
        }
        var expected = WitchLayer()
        expected.draw(RenderWitch(WitchBody(at: player)), cameraX: center.x, cameraY: center.y,
                      columns: side, rows: side)
        XCTAssertFalse(expected.pixels == witch.pixels, "no mark lies on her")
        for index in marks { expected.hide(column: index % side, row: index / side) }
        XCTAssertTrue(expected.pixels == witch.pixels, "hidden at the marks and nowhere else, offset \(cameraOffset)")
    }

    /// Draws marks with the player far off screen.
    private func drawMarks(_ marks: [PlayerOverlay.Mark], into pixels: inout [UInt32], width: Int, height: Int) {
        PlayerOverlay.drawMarks(marks, player: CellPosition(x: 100, y: 100), cameraX: 0, cameraY: 0,
                                into: &pixels, width: width, height: height)
    }
}
