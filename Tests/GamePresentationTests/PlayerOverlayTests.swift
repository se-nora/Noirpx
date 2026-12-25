import XCTest
@testable import GamePresentation
@testable import SimulationCore

final class PlayerOverlayTests: XCTestCase {
    private let black = UInt32(0xff000000).littleEndian
    private let white = UInt32(0xffffffff).littleEndian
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
            case .fire: expected = (45, 45)
            case .oil: expected = (45, 0)
            case .pitch: expected = (73, 0)
            default: expected = (0, 0)
            }
            XCTAssertEqual(count(material, isBurning: true), expected.burning, "burning \(material)")
            XCTAssertEqual(count(material, isBurning: false), expected.cold, "cold \(material)")
        }

        func isPitchMark(_ x: Int, _ y: Int) -> Bool {
            PlayerOverlay.isMarkCell(material: .pitch, isBurning: true, worldX: x, worldY: y, player: player)
        }
        for (x, y) in [(-3, -2), (3, -2), (-3, 8), (3, 8)] {
            XCTAssertFalse(isPitchMark(x, y), "corner (\(x), \(y))")
        }
        for (x, y) in [(-3, 3), (3, 3), (0, -2), (0, 8)] {
            XCTAssertTrue(isPitchMark(x, y), "edge (\(x), \(y))")
        }
    }

    func testOriginRoundsTheCameraTarget() {
        XCTAssertEqual(PlayerOverlay.origin(cameraTarget: SIMD2(0, 3)), CellPosition(x: -2, y: -1))
        XCTAssertEqual(PlayerOverlay.origin(cameraTarget: SIMD2(0.5, 2.5)), CellPosition(x: -1, y: -1))
        XCTAssertEqual(PlayerOverlay.origin(cameraTarget: SIMD2(-0.5, -2.5)), CellPosition(x: -3, y: -7))
        for position in [player, CellPosition(x: 17, y: 40), CellPosition(x: -31, y: -8)] {
            let center = FixtureCharacter(position: position).cameraCenter
            XCTAssertEqual(PlayerOverlay.origin(cameraTarget: SIMD2(Float(center.x), Float(center.y))), position)
        }
    }

    func testBlockFillsItsBoxAndClipsToTheBuffer() {
        let width = 20
        let height = 20
        func changedPixels(player: CellPosition, camera: CellPosition) -> Set<Int> {
            var pixels = [UInt32](repeating: 0, count: width * height)
            PlayerOverlay.drawBlock(at: player, into: &pixels, width: width, height: height,
                                    camX: camera.x, camY: camera.y)
            let changed = pixels.indices.filter { pixels[$0] != 0 }
            XCTAssertTrue(changed.allSatisfy { pixels[$0] == PlayerOverlay.blockColor.littleEndian })
            return Set(changed)
        }
        func box(columns: ClosedRange<Int>, rows: ClosedRange<Int>) -> Set<Int> {
            Set(rows.flatMap { row in columns.map { row * width + $0 } })
        }

        let whole = changedPixels(player: CellPosition(x: 3, y: -8), camera: CellPosition(x: 5, y: -7))
        XCTAssertEqual(whole.count, 45)
        XCTAssertEqual(whole, box(columns: 8...12, rows: 2...10))
        let origin = CellPosition(x: 0, y: 0)
        XCTAssertEqual(changedPixels(player: CellPosition(x: -13, y: -12), camera: origin),
                       box(columns: 0...1, rows: 13...19), "bottom left corner")
        XCTAssertEqual(changedPixels(player: CellPosition(x: 7, y: 6), camera: origin),
                       box(columns: 17...19, rows: 0...3), "top right corner")
        XCTAssertEqual(changedPixels(player: CellPosition(x: 100, y: 100), camera: origin), [], "off screen")
    }

    func testMarksContrastWithUnmarkedNeighbors() {
        func centerColor(surround: UInt32) -> UInt32 {
            var pixels = [UInt32](repeating: surround, count: 9)
            PlayerOverlay.drawMarks([.init(index: 4, parity: 0)], into: &pixels, width: 3, height: 3)
            return pixels[4]
        }
        XCTAssertEqual(centerColor(surround: white), black)
        XCTAssertEqual(centerColor(surround: black), white)

        for ends in [(black, white), (white, black)] {
            var pixels = [ends.0, PlayerOverlay.blockColor.littleEndian, ends.1]
            PlayerOverlay.drawMarks([.init(index: 1, parity: 0)], into: &pixels, width: 3, height: 1)
            XCTAssertEqual(pixels, [ends.0, white, ends.1], "a tie gives white")
        }
    }

    func testEnclosedMarkFollowsParity() {
        for (parity, expected) in [(0, black), (1, white)] {
            var pixels = [UInt32](repeating: white, count: 9)
            let marks = [1, 3, 5, 7].map { PlayerOverlay.Mark(index: $0, parity: 1 - parity) }
                + [PlayerOverlay.Mark(index: 4, parity: parity)]
            PlayerOverlay.drawMarks(marks, into: &pixels, width: 3, height: 3)
            XCTAssertEqual(pixels[4], expected, "parity \(parity)")

            var single = [PlayerOverlay.blockColor.littleEndian]
            PlayerOverlay.drawMarks([.init(index: 0, parity: parity)], into: &single, width: 1, height: 1)
            XCTAssertEqual(single, [expected], "1x1 parity \(parity)")
        }
    }

    func testMarkOrderDoesNotMatter() {
        let marks = [0, 1, 5, 6, 7, 11, 13].map { PlayerOverlay.Mark(index: $0, parity: $0 & 1) }
        let background = (0..<16).map { $0 % 3 == 0 ? black : PlayerOverlay.blockColor.littleEndian }
        var forward = background
        PlayerOverlay.drawMarks(marks, into: &forward, width: 4, height: 4)
        var reversed = background
        PlayerOverlay.drawMarks(marks.reversed(), into: &reversed, width: 4, height: 4)
        XCTAssertEqual(forward, reversed)
        XCTAssertNotEqual(forward, background)
    }

    /// Pixels 2 and 3 are consecutive in memory but on different rows: a black
    /// one counted as a neighbor would tie and turn the mark white.
    func testMarksIgnoreTheAdjacentPixelOnAnotherRow() {
        for (mark, other) in [(2, 3), (3, 2)] {
            var pixels = [UInt32](repeating: white, count: 9)
            pixels[other] = black
            PlayerOverlay.drawMarks([.init(index: mark, parity: 1)], into: &pixels, width: 3, height: 3)
            XCTAssertEqual(pixels[mark], black, "mark at \(mark)")
        }
    }

    func testEveryPathDrawsTheSameBlockAndMarks() throws {
        let marked = [CellPosition(x: 0, y: 2), CellPosition(x: 1, y: 5), CellPosition(x: 3, y: 3)]
        let acid = CellPosition(x: 0, y: 0)
        let lava = CellPosition(x: 2, y: 6)
        let cells: [(position: CellPosition, material: Material, isBurning: Bool)] = [
            (marked[0], .fire, false), (marked[1], .oil, true), (marked[2], .pitch, true),
            (acid, .acid, false), (lava, .lava, false),
        ]
        let side = Simulation.chunkWidth
        var materials = [Material](repeating: .empty, count: side * side)
        var thermal = [ThermalCellState](repeating: .zero, count: side * side)
        for cell in cells {
            materials[cell.position.y * side + cell.position.x] = cell.material
            thermal[cell.position.y * side + cell.position.x].isBurning = cell.isBurning
        }
        let snapshot = SimulationSnapshot(
            tick: 4, seed: 1, randomState: 1,
            chunks: [ChunkSnapshot(position: ChunkPosition(x: 0, y: 0), cells: materials, thermalStates: thermal)],
            blastFlash: BlastFlash(cells: [], tick: 0), projectiles: [], debris: [], rigidBodies: []
        )
        let character = FixtureCharacter(position: player)
        let center = character.cameraCenter
        let target = SIMD2(Float(center.x), Float(center.y))
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: 160, drawableHeight: 160, center: center,
                                                     longEdgeCells: 16))
        XCTAssertEqual(viewport.columns, 16)
        XCTAssertEqual(viewport.rows, 16)
        let camera = RenderCamera(position: target, columns: 16, rows: 16, longEdgeCells: 16)
        let frame = RenderFrame(materialDirtyRects: [], creatures: [], particleEmitters: [], lightSources: [],
                                camera: CameraData(targetCenter: target, zoom: 1), tick: snapshot.tick)

        let direct = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, character: character,
                                             frame: snapshot.tick)
        let framed = FixturePixels.rasterizeFromRenderFrame(renderFrame: frame, viewport: viewport,
                                                            camera: camera, snapshot: snapshot)
        let pass = MaterialPassCPU().execute(viewport: viewport, frame: frame, camera: camera, snapshot: snapshot)
        XCTAssertEqual(direct.pixels, framed.pixels)
        XCTAssertEqual(direct.pixels, pass)
        XCTAssertEqual(direct.renderedChunks, 1)
        XCTAssertEqual(framed.renderedChunks, 1)

        func color(at cell: CellPosition) -> UInt32 {
            let pixel = (7 - cell.y + center.y) * 16 + cell.x - center.x + 8
            return FixturePixels.loadRGBA(direct.pixels, pixel: pixel)
        }
        for cell in marked {
            XCTAssertTrue([0xff000000, 0xffffffff].contains(color(at: cell)), "mark at \(cell)")
        }
        for cell in [player, acid, lava] {
            XCTAssertEqual(color(at: cell), PlayerOverlay.blockColor, "block at \(cell)")
        }
    }
}
