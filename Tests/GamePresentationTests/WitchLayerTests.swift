import XCTest
@testable import GamePresentation
@testable import SimulationCore

/// One of the layer's two pictures, so that the helpers work on both.
private protocol PlacedPicture {
    var pixels: [UInt8] { get }
    var column: Int { get }
    var row: Int { get }
}

extension WitchLayer: PlacedPicture {}

private struct HatPicture: PlacedPicture {
    let pixels: [UInt8]
    let column: Int
    let row: Int

    init(_ layer: WitchLayer) {
        pixels = layer.hatPixels
        column = layer.hatColumn
        row = layer.hatRow
    }
}

/// The witch's picture on the cell grid: which joints it shows, where it lies,
/// what is in front of it and how it reaches the output image.
final class WitchLayerTests: XCTestCase {
    private struct Cell: Hashable {
        let column: Int
        let row: Int
    }

    private static let side = WitchRasterizer.pixelsPerCell
    /// Cells per side of a picture.
    private static let span = WitchRasterizer.width / WitchRasterizer.pixelsPerCell
    private static let columns = 40
    private static let rows = 30
    private let player = CellPosition(x: -37, y: -90)
    private let camera = CellPosition(x: -30, y: -85)

    // MARK: - Which joints

    func testDrawnWitchIsHalfwayBetweenTwoTicks() {
        let current = RenderWitch(WitchBody(at: player))
        let previous = shifted(current, x: -1024)
        let drawn = frame(current, tick: 10).drawnWitch(previous: frame(previous, tick: 9), alpha: 0.5)
        XCTAssertEqual(drawn, shifted(current, x: -512), "4 cells per tick is 1024 Q8")
        XCTAssertEqual(frame(current, tick: 10).drawnWitch(previous: frame(previous, tick: 9), alpha: 1), current)
        XCTAssertEqual(frame(current, tick: 10).drawnWitch(previous: nil, alpha: 0.5), current)
    }

    func testDrawnWitchIsNotBlendedAcrossRunsTeleportsAndEqualTicks() {
        let current = RenderWitch(WitchBody(at: player))
        let near = shifted(current, x: -1024)
        XCTAssertEqual(frame(current, tick: 3).drawnWitch(previous: frame(near, tick: 500), alpha: 0.5), current,
                       "a new run starts at a lower tick")
        XCTAssertEqual(frame(current, tick: 10).drawnWitch(previous: frame(near, tick: 10), alpha: 0.5), current,
                       "equal ticks")
        XCTAssertEqual(frame(current, tick: 10).drawnWitch(previous: frame(nil, tick: 9), alpha: 0.5), current,
                       "no witch published before")
        let far = shifted(current, x: -33 * 256)
        XCTAssertEqual(frame(current, tick: 10).drawnWitch(previous: frame(far, tick: 9), alpha: 0.5), current,
                       "a jump of 33 cells")
        var body = WitchBody(at: CellPosition(x: player.x - 1, y: player.y))
        let before = RenderWitch(body)
        body.place(at: player)
        let placed = RenderWitch(body)
        XCTAssertNotEqual(before.joints, placed.joints)
        XCTAssertEqual(frame(placed, tick: 10).drawnWitch(previous: frame(before, tick: 9), alpha: 0.5), placed,
                       "placed anew")
    }

    func testFrameWithoutAWitchDrawsHerIdleAtThePlayerPosition() {
        let idle = RenderWitch(WitchBody(at: player))
        XCTAssertEqual(idle.facing, .right)
        let explicit = frame(nil, tick: 10, target: SIMD2(-17, -86), playerPosition: player)
        XCTAssertEqual(explicit.playerPosition, player, "the camera target is 20 cells away")
        XCTAssertEqual(explicit.drawnWitch(previous: frame(shifted(idle, x: 256), tick: 9), alpha: 0.5), idle)

        let center = FixtureCharacter(position: player).cameraCenter
        let derived = frame(nil, tick: 10, target: SIMD2(Float(center.x), Float(center.y)))
        XCTAssertEqual(derived.playerPosition, player)
        XCTAssertEqual(derived.drawnWitch(previous: nil, alpha: 1), idle)
    }

    func testBuilderPublishesTheCharacterPosition() {
        var animationTracking = CreatureAnimationTracking()
        let frame = RenderFrameBuilder.make(
            snapshot: snapshot([]), character: FixtureCharacter(position: player), witch: nil,
            creatures: [], blastFlash: nil, projectileSnapshots: [], debrisSnapshots: [], rigidBodySnapshots: [],
            animationTracking: &animationTracking)
        XCTAssertEqual(frame.playerPosition, player)
    }

    // MARK: - Where

    func testPictureIsPlacedOnTheGridAtNegativeCoordinates() {
        let layer = drawn()
        XCTAssertEqual(layer.column, 4)
        XCTAssertEqual(layer.row, 2)
        let picture = WitchRasterizerFixtures.draw(RenderWitch(WitchBody(at: player)).joints)
        XCTAssertEqual(picture.origin, CellPosition(x: -46, y: -96))
        XCTAssertEqual(layer.pixels, picture.pixels)

        XCTAssertEqual(drawn(camera: CellPosition(x: -20, y: -85)).column, -6)
        XCTAssertEqual(drawn(camera: CellPosition(x: -30, y: -96)).row, -9)
    }

    /// After standing for two seconds her picture is as tall as her box.
    func testSettledWitchMeasuresHerBox() {
        let standing = FixtureCharacter(position: player, grounded: true, verticalVelocity: 0, verticalRemainder: 0)
        for direction in [1, -1] {
            var body = WitchBody(at: player)
            for tick in 0..<120 {
                body.advance(before: standing, after: standing, horizontal: tick == 0 ? direction : 0,
                             isBlocked: { $0.y < self.player.y })
            }
            XCTAssertEqual(body.facing, direction > 0 ? .right : .left)
            XCTAssertNil(body.lastError)
            var layer = WitchLayer()
            layer.draw(RenderWitch(body), cameraX: camera.x, cameraY: camera.y, columns: Self.columns, rows: Self.rows)
            let drawnRows = (0..<WitchRasterizer.height).filter { row in
                (0..<WitchRasterizer.width).contains { layer.pixels[4 * (row * WitchRasterizer.width + $0) + 3] != 0 }
            }
            print("WITCH_SETTLED facing=\(body.facing) rows=\(drawnRows.count)")
            XCTAssertEqual(drawnRows.count, FixtureCharacter.height * Self.side)
        }
    }

    /// A view cuts her where it ends: the small view shows what the middle of a
    /// larger one shows.
    func testPictureIsClippedToTheView() {
        let scale = 4
        let positions: [(name: String, x: Int, y: Int, isVisible: Bool)] = [
            ("center", 0, 0, true), ("left", -21, 0, true), ("right", 18, 0, true),
            ("bottom", 0, -18, true), ("top", 0, 11, true), ("bottom left", -21, -18, true),
            ("top right", 18, 11, true), ("off left", -36, 0, false), ("off right", 32, 0, false),
            ("off bottom", 0, -32, false), ("off top", 0, 28, false), ("far away", 5000, -5000, false),
        ]
        func image(columns: Int, rows: Int, player: CellPosition) -> [UInt8] {
            let layer = drawn(player: player, camera: camera, columns: columns, rows: rows)
            var image = [UInt8](repeating: 7, count: columns * rows * scale * scale * 4)
            layer.composite(onto: &image, width: columns * scale, height: rows * scale,
                            lightMap: light(0, columns: columns, rows: rows), ambient: 1)
            return image
        }
        for position in positions {
            let player = CellPosition(x: camera.x + position.x, y: camera.y + position.y)
            let small = image(columns: Self.columns, rows: Self.rows, player: player)
            let large = image(columns: 2 * Self.columns, rows: 2 * Self.rows, player: player)
            let width = Self.columns * scale, height = Self.rows * scale
            var middle: [UInt8] = []
            for y in 0..<height {
                let start = 4 * ((y + height / 2) * 2 * width + width / 2)
                middle += large[start..<(start + 4 * width)]
            }
            XCTAssertTrue(small == middle, position.name)
            XCTAssertEqual(small.contains { $0 != 7 }, position.isVisible, position.name)
        }
    }

    // MARK: - In front of her

    func testHideEmptiesOnlyItsCell() throws {
        let layer = drawn()
        for cell in try bodyCells(of: layer) {
            var covered = layer
            covered.hide(column: cell.column, row: cell.row)
            XCTAssertTrue(covered.pixels == emptied([cell], of: layer), "\(cell)")
            XCTAssertNotEqual(covered.pixels, layer.pixels, "\(cell)")
        }
        var untouched = layer
        for (column, row) in [(3, 2), (28, 2), (4, 1), (4, 26), (-100, -100), (Int(Int32.max), 2)] {
            untouched.hide(column: column, row: row)
        }
        XCTAssertEqual(untouched.pixels, layer.pixels)
    }

    func testOpaqueDynamicLayersHideTheirCells() throws {
        let layer = drawn()
        let cells = try bodyCells(of: layer)
        let front = Set([cells[0], cells[cells.count / 2], Cell(column: 0, row: 0),
                         Cell(column: Self.columns - 1, row: Self.rows - 1)])
        for index in 2...4 {
            var covered = layer
            covered.applyDynamicLayers(layers([index: (front, [200, 100, 50, 255])]))
            XCTAssertTrue(covered.pixels == emptied(front, of: layer), "layer \(index)")
        }
        for index in [2, 4] {
            var covered = layer
            covered.applyDynamicLayers(layers([index: (front, [200, 100, 50, 254])]))
            XCTAssertEqual(covered.pixels, layer.pixels, "layer \(index) draws only at alpha 255")
        }
        for index in [0, 1, 5] {
            var covered = layer
            covered.applyDynamicLayers(layers([index: (front, [200, 100, 50, 255])]))
            XCTAssertEqual(covered.pixels, layer.pixels, "layer \(index) is not in front")
        }
        var covered = layer
        covered.applyDynamicLayers(Array(layers([3: (front, [200, 100, 50, 255])]).prefix(3)))
        XCTAssertEqual(covered.pixels, layer.pixels, "a missing layer hides nothing")
    }

    func testTranslucentParticleBlendsAsItDoesOnCells() throws {
        let layer = drawn()
        let cell = try mixedCell(of: layer)
        let dynamic = layers([3: ([cell], [200, 100, 50, 128])])
        var covered = layer
        covered.applyDynamicLayers(dynamic)
        XCTAssertTrue(covered.pixels == blended([cell], [200, 100, 50], alpha: 128, over: layer.pixels, of: layer))

        // The same colours as whole cells.
        let pixel = cell.row * Self.columns + cell.column
        for texel in texels(of: cell, in: layer) where layer.pixels[4 * texel + 3] != 0 {
            var cells = [UInt8](repeating: 255, count: Self.columns * Self.rows * 4)
            for channel in 0..<3 { cells[4 * pixel + channel] = layer.pixels[4 * texel + channel] }
            RenderGraph.compositeDynamicLayers(dynamic, onto: &cells, pixelCount: Self.columns * Self.rows)
            XCTAssertEqual(Array(covered.pixels[(4 * texel)..<(4 * texel + 3)]),
                           Array(cells[(4 * pixel)..<(4 * pixel + 3)]))
        }
    }

    func testFlashBlendsWhereItCoversHer() throws {
        let layer = drawn()
        let cell = try mixedCell(of: layer)
        let flash = BlastFlash(cells: [worldCell(cell)], tick: 100)
        var cells = [UInt8](repeating: 0, count: Self.columns * Self.rows * 4)
        let coverage = try XCTUnwrap(applyFlash(flash, tick: 101, to: &cells))
        XCTAssertEqual(coverage.alpha, 233)

        var front: Set<Cell> = []
        for row in 0..<Self.rows {
            for column in 0..<Self.columns {
                let isChanged = cells[4 * (row * Self.columns + column) + 3] != 0
                XCTAssertEqual(coverage.contains(column: column, row: row), isChanged, "\(column), \(row)")
                if isChanged { front.insert(Cell(column: column, row: row)) }
            }
        }
        XCTAssertEqual(coverage.bits.reduce(0) { $0 + $1.nonzeroBitCount }, front.count)
        XCTAssertTrue(front.contains(cell))
        XCTAssertGreaterThan(front.count, 1, "the ring")

        let color = FixturePixels.blastFlashColor
        let rgb = [UInt8(color & 0xff), UInt8(color >> 8 & 0xff), UInt8(color >> 16 & 0xff)]
        var covered = layer
        covered.applyFlash(coverage)
        XCTAssertTrue(covered.pixels == blended(front, rgb, alpha: 233, over: layer.pixels, of: layer))

        var untouched = layer
        untouched.applyFlash(nil)
        XCTAssertEqual(untouched.pixels, layer.pixels)
    }

    func testInactiveFlashHasNoCoverage() {
        var cells = [UInt8](repeating: 0, count: Self.columns * Self.rows * 4)
        let flash = BlastFlash(cells: [player], tick: 100)
        XCTAssertNil(applyFlash(BlastFlash(cells: [], tick: 100), tick: 100, to: &cells))
        XCTAssertNil(applyFlash(flash, tick: 99, to: &cells))
        XCTAssertNil(applyFlash(flash, tick: 112, to: &cells))
        XCTAssertNotNil(applyFlash(flash, tick: 111, to: &cells))
    }

    func testFrontLayersApplyInDrawOrder() throws {
        let layer = drawn()
        let cell = try mixedCell(of: layer)
        let opaque: (Set<Cell>, [UInt8]) = ([cell], [9, 9, 9, 255])
        let particle: (Set<Cell>, [UInt8]) = ([cell], [200, 100, 50, 128])

        var covered = layer
        covered.applyDynamicLayers(layers([2: opaque, 3: particle]))
        XCTAssertTrue(covered.pixels == emptied([cell], of: layer), "a particle over a projectile")

        covered = layer
        covered.applyDynamicLayers(layers([3: particle, 4: opaque]))
        XCTAssertTrue(covered.pixels == emptied([cell], of: layer), "a creature over a particle")

        covered = layer
        covered.applyDynamicLayers(layers([3: particle]))
        var cells = [UInt8](repeating: 0, count: Self.columns * Self.rows * 4)
        let flash = BlastFlash(cells: [worldCell(cell)], tick: 100)
        covered.applyFlash(applyFlash(flash, tick: 100, to: &cells))
        let color = FixturePixels.blastFlashColor
        let rgb = [UInt8(color & 0xff), UInt8(color >> 8 & 0xff), UInt8(color >> 16 & 0xff)]
        let once = blended([cell], [200, 100, 50], alpha: 128, over: layer.pixels, of: layer)
        XCTAssertTrue(covered.pixels == blended([cell], rgb, alpha: 255, over: once, of: layer),
                      "a flash over a particle")
    }

    func testExitDashesHideTheCellsTheMarkerDraws() {
        let layer = drawn()
        let boundaryRow = player.y + 4
        for tick: UInt64 in [0, 8, 16, 24] {
            var marker = [UInt8](repeating: 0, count: Self.columns * Self.rows * 4)
            ExitBandMarker.draw(into: &marker, columns: Self.columns, rows: Self.rows, boundaryRow: boundaryRow,
                                tick: tick, cameraX: camera.x, cameraY: camera.y)
            let front = Set((0..<(Self.columns * Self.rows)).filter { marker[4 * $0 + 3] != 0 }
                .map { Cell(column: $0 % Self.columns, row: $0 / Self.columns) })
            XCTAssertEqual(front.count, Self.columns / 2)
            var covered = layer
            covered.hideExitDashes(boundaryRow: boundaryRow, tick: tick)
            XCTAssertTrue(covered.pixels == emptied(front, of: layer), "tick \(tick)")
            XCTAssertNotEqual(covered.pixels, layer.pixels)
        }
        var untouched = layer
        untouched.hideExitDashes(boundaryRow: nil, tick: 0)
        untouched.hideExitDashes(boundaryRow: 500, tick: 0)
        XCTAssertEqual(untouched.pixels, layer.pixels)
    }

    /// In the whole picture, every cell that something in front of her changes
    /// shows that thing alone; every other cell looks as it does without it.
    func testWholePictureKeepsEveryFrontLayerInFrontOfHer() throws {
        let side = Self.side, width = Self.columns * side, height = Self.rows * side
        let center = CellPosition(x: player.x + 2, y: player.y + 4)
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: Double(width), drawableHeight: Double(height),
                                                     center: camera, longEdgeCells: Self.columns, worldBounds: nil))
        XCTAssertEqual([viewport.columns, viewport.rows], [Self.columns, Self.rows])
        let target = SIMD2(Float(camera.x), Float(camera.y))
        let renderCamera = RenderCamera(position: target, columns: Self.columns, rows: Self.rows,
                                        longEdgeCells: Self.columns)
        func frame(creatures: [RenderCreature] = [], projectiles: [ProjectileSnapshot] = [],
                   debris: [DebrisParticleSnapshot] = [], pickups: [RenderPickup] = [], boss: RenderBoss? = nil,
                   exitBoundaryRow: Int? = nil) -> RenderFrame {
            RenderFrame(creatures: creatures, particleEmitters: [], lightSources: [],
                        camera: CameraData(targetCenter: target), tick: 4, projectiles: projectiles, debris: debris,
                        pickups: pickups, boss: boss, exitBoundaryRow: exitBoundaryRow, playerPosition: player)
        }
        /// The whole picture, and the lit cells under her at the same size.
        func pictures(_ frame: RenderFrame, _ snapshot: SimulationSnapshot,
                      userInterface: LayerOutput? = nil) -> (whole: [UInt8], cells: [UInt8]) {
            var layers = RenderGraph.executeHeadless(frame: frame, viewport: viewport, camera: renderCamera,
                                                     snapshot: snapshot)
            if let userInterface { layers[6] = userInterface }
            let whole = RenderGraph.image(layers, viewport: viewport, frame: frame, camera: renderCamera,
                                          snapshot: snapshot, ambient: 1, width: width, height: height)
            let cells = RenderGraph.composite(layers, viewport: viewport, frame: frame, camera: renderCamera,
                                              lighting: .lit(ambient: 1))
            return (whole, upscaleNearest(cells, fromWidth: Self.columns, fromHeight: Self.rows,
                                          toWidth: width, toHeight: height))
        }
        /// The cells in which two pictures differ, and the number of pixels.
        func difference(_ first: [UInt8], _ second: [UInt8]) -> (cells: Set<Cell>, pixels: Int) {
            let changed = (0..<width * height).filter { first[4 * $0..<4 * $0 + 4] != second[4 * $0..<4 * $0 + 4] }
            return (Set(changed.map { Cell(column: $0 % width / side, row: $0 / width / side) }), changed.count)
        }

        let empty = snapshot([])
        let alone = pictures(frame(), empty)
        let her = difference(alone.whole, alone.cells)
        let layer = drawn()
        XCTAssertEqual(her.cells, Set(try bodyCells(of: layer)))
        XCTAssertEqual(her.pixels, (0..<layer.pixels.count / 4).filter { layer.pixels[4 * $0 + 3] != 0 }.count)

        let position = FixedPoint.fromCells(x: center.x, y: center.y)
        let projectile = ProjectileSnapshot(id: 1, blueprintId: "firebolt", position: position, velocity: .zero,
                                            gravityFactor: 1, maxSpeed: 256, lifetimeTicks: 100, age: 0,
                                            hasImpacted: false)
        let debris = DebrisParticleSnapshot(from: DebrisParticle(id: 1, material: .sand, position: position,
                                                                 velocity: .zero, gravityFactor: 128,
                                                                 lifetimeTicks: 120))
        let creature = RenderCreature(id: 1, position: center, kind: .crawler, animationState: .idle,
                                      facing: 1, hitFlashTicks: 0,
                                      joints: CreatureFigureFixture.restingJoints(of: .crawler, at: center),
                                      isFrozen: false, windUpProgress: 0)
        // Its lower corners are empty: the wide upper rows end on her center column.
        let bossPosition = CellPosition(x: center.x - 16, y: center.y - 8)
        let boss = try XCTUnwrap(RenderBoss(BossEncounter(
            arena: BossArena(originX: 0, originY: 0, mirrored: false), status: .engaged,
            health: BossEncounter.maxHealth, position: bossPosition, stage: .recover, stageTicksRemaining: 10,
            patternIndex: 0, target: nil, hitFlashTicksRemaining: 0, addIds: [], rewardPickupIds: []
        )))
        let pickup = RenderPickup(PickupEntity(id: 1, drop: .gold(amount: 5), position: center))
        let column = center.x - camera.x + Self.columns / 2, row = Self.rows / 2 - 1 - center.y + camera.y
        var interface = [UInt8](repeating: 0, count: Self.columns * Self.rows * 4)
        interface.replaceSubrange(4 * (row * Self.columns + column)..<4 * (row * Self.columns + column) + 4,
                                  with: [10, 200, 30, 255])
        let fronts: [(name: String, pictures: (whole: [UInt8], cells: [UInt8]))] = [
            ("projectile", pictures(frame(projectiles: [projectile]), empty)),
            ("debris", pictures(frame(debris: [debris]), empty)),
            ("boss", pictures(frame(boss: boss), empty)),
            ("pickup", pictures(frame(pickups: [pickup]), empty)),
            ("hazard mark", pictures(frame(), snapshot([(center, .fire, false)]))),
            ("exit dash", pictures(frame(exitBoundaryRow: center.y), empty)),
            ("UI cell", pictures(frame(), empty, userInterface: LayerOutput(pixels: interface))),
        ]
        for (name, front) in fronts {
            let changed = difference(front.cells, alone.cells).cells
            XCTAssertFalse(changed.isDisjoint(with: her.cells), "\(name) does not reach her")
            XCTAssertTrue(difference(front.whole, front.cells).cells == her.cells.subtracting(changed),
                          "she shows through the \(name) or is hidden beside it")
            XCTAssertTrue(difference(front.whole, alone.whole).cells.isSubset(of: changed),
                          "the \(name) changes her elsewhere")
        }

        // A creature covers her pixel by pixel, so she shows through its gaps.
        var figures = CreatureFigureLayer()
        figures.draw([creature], cameraX: camera.x, cameraY: camera.y, columns: Self.columns, rows: Self.rows)
        var expected = alone.whole
        figures.composite(onto: &expected, width: width, height: height,
                          lightMap: [UInt8](repeating: 0, count: Self.columns * Self.rows * 4), ambient: 1)
        XCTAssertFalse(difference(expected, alone.whole).cells.isDisjoint(with: her.cells), "the creature does not reach her")
        XCTAssertTrue(pictures(frame(creatures: [creature]), empty).whole == expected)
    }

    // MARK: - Hazard marks

    func testHazardMarksMatchTheChunkWalk() {
        // The box spans four chunks: columns -66...-60, rows -68...-53.
        let corner = CellPosition(x: -66, y: -68)
        let limit = CellPosition(x: SimulationGrid.coordinateLimit - 2, y: SimulationGrid.coordinateLimit - 3)
        let missing = ChunkPosition(x: -1, y: -2)
        let filled: [(name: String, material: Material, isBurning: Bool, marks: Int)] = [
            ("fire", .fire, false, 112), ("burning oil", .oil, true, 112), ("cold oil", .oil, false, 0),
            ("burning pitch", .pitch, true, 158), ("cold pitch", .pitch, false, 0), ("water", .water, false, 0),
        ]
        for fill in filled {
            for position in [player, corner, CellPosition(x: 20, y: 30)] {
                let world = snapshot(around(position).map { ($0, fill.material, fill.isBurning) })
                let camera = FixtureCharacter(position: position).cameraCenter
                let marks = assertMarks(in: world, player: position, camera: camera, fill.name)
                XCTAssertEqual(marks.count, fill.marks, fill.name)
                assertMarks(in: world, player: position, camera: CellPosition(x: position.x + 20, y: position.y + 17),
                            "\(fill.name), clipped")
                assertMarks(in: world, player: position, camera: CellPosition(x: position.x - 17, y: position.y - 8),
                            "\(fill.name), clipped on the other sides")
            }
        }

        let mixed = around(corner).map { cell -> (CellPosition, Material, Bool) in
            let kind = filled[abs(cell.x * 7 + cell.y * 3) % filled.count]
            return (cell, kind.material, kind.isBurning)
        }
        XCTAssertFalse(assertMarks(in: snapshot(mixed), player: corner, camera: corner, "mixed").isEmpty)
        let pitch = around(corner).map { ($0, Material.pitch, true) }
        let partial = snapshot(pitch, without: missing)
        let cornerCamera = FixtureCharacter(position: corner).cameraCenter
        XCTAssertLessThan(assertMarks(in: partial, player: corner, camera: cornerCamera, "a missing chunk").count, 158)

        let valid = around(limit).filter { (try? SimulationGrid.validate($0)) != nil }
        let atLimit = assertMarks(in: snapshot(valid.map { ($0, .fire, false) }), player: limit, camera: limit,
                                  "the edge of the world")
        XCTAssertEqual(atLimit.count, 12, "3 columns and 4 rows lie inside")
    }

    func testBurningPitchMarksBesideTheBoxButNotAtItsCorner() {
        let side = CellPosition(x: player.x - 1, y: player.y + 3)
        XCTAssertEqual(assertMarks(in: snapshot([(side, .pitch, true)]), player: player, camera: player, "side").count, 1)
        let corner = CellPosition(x: player.x - 1, y: player.y - 1)
        XCTAssertEqual(assertMarks(in: snapshot([(corner, .pitch, true)]), player: player, camera: player, "corner"), [])
    }

    func testHazardMarksHideTheirCells() {
        let world = snapshot(around(player).filter { ($0.x + $0.y) % 3 == 0 }.map { ($0, .pitch, true) })
        let marks = assertMarks(in: world, player: player, camera: camera, "marks")
        XCTAssertFalse(marks.isEmpty)
        let layer = drawn()
        var covered = layer
        covered.hideHazardMarks(in: world, player: player)
        let front = Set(marks.map { Cell(column: $0[0] % Self.columns, row: $0[0] / Self.columns) })
        XCTAssertTrue(covered.pixels == emptied(front, of: layer))
        XCTAssertNotEqual(covered.pixels, layer.pixels)
    }

    // MARK: - Light and scale

    /// Light 0, ambient 0: the wand's glow keeps half its colour, the rest is black.
    func testOnlyTheGlowIsSeenInTheDark() {
        let halves: [[UInt8]: [UInt8]] = [[80, 170, 210]: [40, 85, 105], [160, 232, 255]: [80, 116, 128],
                                          [240, 252, 255]: [120, 126, 128]]
        let layer = drawn()
        var seen: Set<[UInt8]> = []
        let image = composited(layer, light: light(0), ambient: 0)
        forEachTexel(of: layer) { texel, pixel in
            let rgb = Array(layer.pixels[(4 * texel)..<(4 * texel + 3)])
            let result = Array(image[(4 * pixel)..<(4 * pixel + 4)])
            switch layer.pixels[4 * texel + 3] {
            case WitchRasterizer.glowAlpha:
                seen.insert(rgb)
                XCTAssertEqual(result, (halves[rgb] ?? []) + [255])
            case WitchRasterizer.litAlpha: XCTAssertEqual(result, [0, 0, 0, 255])
            default: XCTAssertEqual(result, [7, 7, 7, 7], "nothing is drawn")
            }
        }
        XCTAssertFalse(seen.isEmpty)
    }

    func testLightAboveTheFloorReplacesIt() {
        let layer = drawn()
        for (level, glow, lit) in [(UInt8(51), Float(0.75), Float(0.45)), (UInt8(153), Float(0.85), Float(0.85))] {
            let image = composited(layer, light: light(level), ambient: 0.25)
            forEachTexel(of: layer) { texel, pixel in
                let alpha = layer.pixels[4 * texel + 3]
                guard alpha != 0 else { return }
                for channel in 0..<3 {
                    let expected = Float(layer.pixels[4 * texel + channel]) * (alpha == 255 ? lit : glow)
                    XCTAssertEqual(Float(image[4 * pixel + channel]), expected, accuracy: 0.51)
                }
            }
        }
    }

    func testLightIsReadBetweenCellsAndClampedAtTheEdge() throws {
        let layer = drawn()
        // A lit texel in the last column of a cell: its centre is 0.375 of the
        // way from this cell's centre to the next one's.
        let texel = try XCTUnwrap((0..<(WitchRasterizer.byteCount / 4)).first {
            $0 % Self.side == 3 && layer.pixels[4 * $0 + 3] == 255 && layer.pixels[4 * $0] > 50
        })
        let column = layer.column + texel % WitchRasterizer.width / Self.side
        var map = light(0)
        for row in 0..<Self.rows { for byte in 0..<4 { map[4 * (row * Self.columns + column + 1) + byte] = 255 } }
        let image = composited(layer, light: map, ambient: 0)
        forEachTexel(of: layer) { other, pixel in
            guard other == texel else { return }
            for channel in 0..<3 {
                XCTAssertEqual(Float(image[4 * pixel + channel]), Float(layer.pixels[4 * texel + channel]) * 0.375,
                               accuracy: 0.51)
            }
        }

        // The middle of her box is in the last column, the only one lit.
        let edge = drawn(player: CellPosition(x: camera.x + 16, y: camera.y))
        map = light(0)
        for row in 0..<Self.rows { for byte in 0..<4 { map[4 * (row * Self.columns + Self.columns - 1) + byte] = 255 } }
        let edgeImage = composited(edge, light: map, ambient: 0)
        var checked = 0
        forEachTexel(of: edge) { texel, pixel in
            guard pixel % (Self.columns * Self.side) >= Self.columns * Self.side - 2,
                  edge.pixels[4 * texel + 3] == 255 else { return }
            checked += 1
            XCTAssertEqual(edgeImage[(4 * pixel)..<(4 * pixel + 3)], edge.pixels[(4 * texel)..<(4 * texel + 3)])
        }
        XCTAssertGreaterThan(checked, 0)
    }

    func testEveryOutlineTexelIsDrawnFromScaleFour() {
        let columns = 500, rows = 280
        for player in [CellPosition(x: -2, y: -4), CellPosition(x: 235, y: -130), CellPosition(x: -240, y: 120)] {
            let layer = drawn(player: player, camera: CellPosition(x: 0, y: 0), columns: columns, rows: rows)
            let outline = (0..<(WitchRasterizer.byteCount / 4)).filter {
                Array(layer.pixels[(4 * $0)..<(4 * $0 + 4)]) == [12, 9, 17, 255]
            }
            XCTAssertGreaterThan(outline.count, 50)
            for scale in [4, 4.5, 5, 6, 7.3, 8] {
                let dropped = droppedTexels(layer, scale: scale, columns: columns, rows: rows)
                XCTAssertTrue(outline.allSatisfy {
                    !dropped.columns.contains($0 % WitchRasterizer.width)
                        && !dropped.rows.contains($0 / WitchRasterizer.width)
                }, "scale \(scale), player \(player)")
            }
            for scale in [2, 3, 3.5] {
                let dropped = droppedTexels(layer, scale: scale, columns: columns, rows: rows)
                print("WITCH_SCALE_DROPS scale=\(scale) player=\(player.x),\(player.y)"
                    + " columns=\(dropped.columns) rows=\(dropped.rows)")
            }
        }
    }

    /// At integer scales the texel is exactly the floor of the pixel centre, even
    /// where the centre lies on a texel edge.
    func testTexelIsTheExactFloorAtIntegerScales() {
        let columns = 509, rows = 286
        for player in [CellPosition(x: 240, y: -140), CellPosition(x: -256, y: 130), CellPosition(x: 1, y: 2)] {
            let layer = drawn(player: player, camera: CellPosition(x: 0, y: 0), columns: columns, rows: rows)
            for scale in 1...8 {
                func exact(_ pixel: Int, origin: Int) -> Int? {
                    let texel = 2 * (2 * pixel + 1) / scale - 4 * origin
                    return (0..<WitchRasterizer.width).contains(texel) ? texel : nil
                }
                let width = columns * scale, height = rows * scale
                let middleX = min(max((layer.column + Self.span / 2) * scale, 0), width - 1)
                let middleY = min(max((layer.row + Self.span / 2) * scale, 0), height - 1)
                for x in 0..<width {
                    XCTAssertEqual(layer.texel(atX: x, y: middleY, width: width, height: height)
                        .map { $0 % WitchRasterizer.width }, exact(x, origin: layer.column), "scale \(scale), x \(x)")
                }
                for y in 0..<height {
                    XCTAssertEqual(layer.texel(atX: middleX, y: y, width: width, height: height)
                        .map { $0 / WitchRasterizer.width }, exact(y, origin: layer.row), "scale \(scale), y \(y)")
                }
            }
        }
    }

    func testBuffersAreReused() {
        var layer = drawn()
        let world = snapshot(around(player).map { ($0, .pitch, true) })
        let front = layers([3: ([Cell(column: 14, row: 15)], [200, 100, 50, 128])])
        let address = layer.pixels.withUnsafeBufferPointer { $0.baseAddress }
        for step in 0..<100 {
            layer.draw(RenderWitch(WitchBody(at: CellPosition(x: player.x + step % 7, y: player.y))),
                       cameraX: camera.x, cameraY: camera.y, columns: Self.columns, rows: Self.rows)
            layer.hideHazardMarks(in: world, player: player)
            layer.applyDynamicLayers(front)
            layer.hideExitDashes(boundaryRow: player.y, tick: UInt64(step))
            XCTAssertEqual(layer.pixels.withUnsafeBufferPointer { $0.baseAddress }, address, "draw \(step)")
        }
    }

    // MARK: - The hat off her head

    func testAFreeHatIsDrawnInItsPlace() {
        let layer = drawnWithHat(at: hatCell)
        XCTAssertTrue(layer.isHatDrawn)
        XCTAssertEqual(layer.hatColumn, 19)
        XCTAssertEqual(layer.hatRow, 3)
        let free = witch(hatAt: hatCell)
        var rasterizer = WitchRasterizer()
        var hat = [UInt8](repeating: 0, count: WitchRasterizer.byteCount)
        _ = rasterizer.rasterizeHat(joints: free.freeHat!.joints, facing: .right, into: &hat)
        XCTAssertTrue(layer.hatPixels == hat)
        var her = [UInt8](repeating: 0, count: WitchRasterizer.byteCount)
        _ = rasterizer.rasterize(joints: free.joints, facing: .right, isHatWorn: false, isWandHeld: true, into: &her)
        XCTAssertTrue(layer.pixels == her)

        // Both pictures and nothing else; full ambient light keeps the colours.
        let image = composited(layer, light: light(0), ambient: 1)
        var expected = [UInt8](repeating: 7, count: image.count)
        paint(layer, onto: &expected)
        paint(HatPicture(layer), onto: &expected)
        XCTAssertTrue(image == expected)
    }

    func testAFreeHatIsDrawnOverHer() {
        let layer = drawnWithHat(at: CellPosition(x: player.x + 2, y: player.y + 4))
        let image = composited(layer, light: light(0), ambient: 1)
        var expected = [UInt8](repeating: 7, count: image.count)
        paint(HatPicture(layer), onto: &expected)
        paint(layer, onto: &expected)
        XCTAssertFalse(image == expected, "they overlap, so the order matters")
        paint(HatPicture(layer), onto: &expected)
        XCTAssertTrue(image == expected)
    }

    func testAFreeHatIsClippedToTheView() {
        let scale = 4, width = Self.columns * 4, height = Self.rows * 4
        // Her hat's base, from the camera; she is far outside the view.
        let positions: [(name: String, x: Int, y: Int, isVisible: Bool)] = [
            ("center", 0, 0, true), ("left", -20, 0, true), ("right", 19, 0, true), ("bottom", 0, -15, true),
            ("top", 0, 13, true), ("bottom left", -20, -15, true), ("top right", 19, 13, true),
            ("off left", -36, 0, false), ("off right", 32, 0, false), ("off bottom", 0, -32, false),
            ("off top", 0, 28, false), ("far away", 5000, -5000, false),
        ]
        func image(columns: Int, rows: Int, hat: CellPosition) -> [UInt8] {
            let layer = drawnWithHat(at: hat, player: CellPosition(x: 3000, y: 3000), columns: columns, rows: rows)
            var image = [UInt8](repeating: 7, count: columns * rows * scale * scale * 4)
            layer.composite(onto: &image, width: columns * scale, height: rows * scale,
                            lightMap: light(0, columns: columns, rows: rows), ambient: 1)
            return image
        }
        for position in positions {
            let hat = CellPosition(x: camera.x + position.x, y: camera.y + position.y)
            let small = image(columns: Self.columns, rows: Self.rows, hat: hat)
            let large = image(columns: 2 * Self.columns, rows: 2 * Self.rows, hat: hat)
            var middle: [UInt8] = []
            for y in 0..<height {
                let start = 4 * ((y + height / 2) * 2 * width + width / 2)
                middle += large[start..<(start + 4 * width)]
            }
            XCTAssertTrue(small == middle, position.name)
            XCTAssertEqual(small.contains { $0 != 7 }, position.isVisible, position.name)
        }
    }

    func testWhatIsInFrontOfHerIsInFrontOfTheHat() throws {
        let layer = drawnWithHat(at: hatCell)
        let hat = HatPicture(layer)
        // The hat is about five cells wide and high.
        let hatCells = try bodyCells(of: hat, atLeast: 6)
        let mixed = try mixedCell(of: hat, atLeast: 6)
        let front: Set<Cell> = [hatCells[0], mixed, try bodyCells(of: layer)[0], Cell(column: 0, row: 0)]

        var covered = layer
        covered.hide(column: mixed.column, row: mixed.row)
        XCTAssertTrue(covered.hatPixels == emptied([mixed], of: hat))
        XCTAssertFalse(covered.hatPixels == layer.hatPixels)
        XCTAssertTrue(covered.pixels == layer.pixels, "her picture does not reach this cell")

        for index in 2...4 {
            covered = layer
            covered.applyDynamicLayers(layers([index: (front, [200, 100, 50, 255])]))
            XCTAssertTrue(covered.hatPixels == emptied(front, of: hat), "layer \(index)")
            XCTAssertTrue(covered.pixels == emptied(front, of: layer), "layer \(index)")
        }

        covered = layer
        covered.applyDynamicLayers(layers([3: (front, [200, 100, 50, 128])]))
        XCTAssertTrue(covered.hatPixels == blended(front, [200, 100, 50], alpha: 128, over: layer.hatPixels, of: hat))
        XCTAssertFalse(covered.hatPixels == layer.hatPixels)

        var cells = [UInt8](repeating: 0, count: Self.columns * Self.rows * 4)
        let coverage = try XCTUnwrap(applyFlash(BlastFlash(cells: [worldCell(mixed)], tick: 100), tick: 101, to: &cells))
        let color = FixturePixels.blastFlashColor
        let rgb = [UInt8(color & 0xff), UInt8(color >> 8 & 0xff), UInt8(color >> 16 & 0xff)]
        covered = layer
        covered.applyFlash(coverage)
        XCTAssertTrue(covered.hatPixels == blended(drawnCells(cells), rgb, alpha: Int(coverage.alpha),
                                                   over: layer.hatPixels, of: hat))
        XCTAssertFalse(covered.hatPixels == layer.hatPixels)

        var marker = [UInt8](repeating: 0, count: Self.columns * Self.rows * 4)
        ExitBandMarker.draw(into: &marker, columns: Self.columns, rows: Self.rows, boundaryRow: hatCell.y, tick: 8,
                            cameraX: camera.x, cameraY: camera.y)
        covered = layer
        covered.hideExitDashes(boundaryRow: hatCell.y, tick: 8)
        XCTAssertTrue(covered.hatPixels == emptied(drawnCells(marker), of: hat))
        XCTAssertFalse(covered.hatPixels == layer.hatPixels)
    }

    func testHazardMarksHideTheHat() {
        let layer = drawnWithHat(at: CellPosition(x: player.x + 2, y: player.y + 4))
        let world = snapshot(around(player).map { ($0, .pitch, true) })
        let marks = PlayerOverlay.hazardMarks(in: world, player: player, cameraX: camera.x, cameraY: camera.y,
                                              columns: Self.columns, rows: Self.rows)
        let front = Set(marks.map { Cell(column: $0.index % Self.columns, row: $0.index / Self.columns) })
        var covered = layer
        covered.hideHazardMarks(in: world, player: player)
        XCTAssertTrue(covered.hatPixels == emptied(front, of: HatPicture(layer)))
        XCTAssertFalse(covered.hatPixels == layer.hatPixels)
    }

    func testAReturnedHatIsNotDrawn() {
        var layer = drawnWithHat(at: hatCell)
        let width = Self.columns * Self.side, height = Self.rows * Self.side
        let x = (layer.hatColumn + Self.span / 2) * Self.side, y = (layer.hatRow + Self.span / 2) * Self.side
        XCTAssertNotNil(layer.hatTexel(atX: x, y: y, width: width, height: height))
        layer.draw(RenderWitch(WitchBody(at: player)), cameraX: camera.x, cameraY: camera.y,
                   columns: Self.columns, rows: Self.rows)
        XCTAssertFalse(layer.isHatDrawn)
        XCTAssertNil(layer.hatTexel(atX: x, y: y, width: width, height: height))
        XCTAssertTrue(composited(layer, light: light(0), ambient: 1)
            == composited(drawn(), light: light(0), ambient: 1))
    }

    func testTheHatsBufferIsReused() {
        var layer = drawnWithHat(at: hatCell)
        let world = snapshot(around(player).map { ($0, .pitch, true) })
        let front = layers([3: ([Cell(column: layer.hatColumn + Self.span / 2,
                                      row: layer.hatRow + Self.span / 2 - 1)], [200, 100, 50, 128])])
        let address = layer.hatPixels.withUnsafeBufferPointer { $0.baseAddress }
        for step in 0..<100 {
            layer.draw(witch(hatAt: CellPosition(x: hatCell.x - step % 7, y: hatCell.y)),
                       cameraX: camera.x, cameraY: camera.y, columns: Self.columns, rows: Self.rows)
            layer.hideHazardMarks(in: world, player: player)
            layer.applyDynamicLayers(front)
            layer.hideExitDashes(boundaryRow: player.y, tick: UInt64(step))
            XCTAssertEqual(layer.hatPixels.withUnsafeBufferPointer { $0.baseAddress }, address, "draw \(step)")
        }
    }

    // MARK: - Upscale

    func testUpscaleSamplesPixelCentres() {
        func gray(_ values: [UInt8]) -> [UInt8] { values.flatMap { [$0, $0, $0, 255] } }
        XCTAssertEqual(upscaleNearest(gray([1, 2, 3, 4]), fromWidth: 2, fromHeight: 2, toWidth: 4, toHeight: 4),
                       gray([1, 1, 2, 2, 1, 1, 2, 2, 3, 3, 4, 4, 3, 3, 4, 4]))
        XCTAssertEqual(upscaleNearest(gray([1, 2]), fromWidth: 2, fromHeight: 1, toWidth: 3, toHeight: 1),
                       gray([1, 2, 2]))
        XCTAssertEqual(upscaleNearest(gray([1, 2]), fromWidth: 1, fromHeight: 2, toWidth: 1, toHeight: 3),
                       gray([1, 2, 2]))
        XCTAssertEqual(upscaleNearest(gray([1, 2, 3]), fromWidth: 3, fromHeight: 1, toWidth: 2, toHeight: 1),
                       gray([1, 3]))
    }

    // MARK: - Helpers

    private func shifted(_ witch: RenderWitch, x: Int32) -> RenderWitch {
        var copy = witch
        copy.joints = witch.joints.map { FixedPoint(x: $0.x + x, y: $0.y) }
        return copy
    }

    private func frame(_ witch: RenderWitch?, tick: UInt64, target: SIMD2<Float> = .zero,
                       playerPosition: CellPosition? = nil) -> RenderFrame {
        RenderFrame(creatures: [], particleEmitters: [], lightSources: [],
                    camera: CameraData(targetCenter: target), tick: tick, witch: witch,
                    playerPosition: playerPosition)
    }

    /// The idle witch of `player`, with nothing in front of her.
    private func drawn(player: CellPosition? = nil, camera: CellPosition? = nil, columns: Int = WitchLayerTests.columns,
                       rows: Int = WitchLayerTests.rows) -> WitchLayer {
        let camera = camera ?? self.camera
        var layer = WitchLayer()
        layer.draw(RenderWitch(WitchBody(at: player ?? self.player)), cameraX: camera.x, cameraY: camera.y,
                   columns: columns, rows: rows)
        return layer
    }

    /// The base of a free hat that is drawn beside her.
    private var hatCell: CellPosition { CellPosition(x: camera.x + 11, y: camera.y) }

    /// The idle witch of `player`, with her hat's base in the middle of `cell`.
    private func witch(hatAt cell: CellPosition, player: CellPosition? = nil) -> RenderWitch {
        let worn = RenderWitch(WitchBody(at: player ?? self.player))
        let base = worn.joints[WitchRig.Joint.hatBase.rawValue]
        let center = FixedPoint.fromCells(x: cell.x, y: cell.y)
        let hat = WitchRig.hatJoints.map {
            FixedPoint(x: worn.joints[$0.rawValue].x - base.x + center.x + 128,
                       y: worn.joints[$0.rawValue].y - base.y + center.y + 128)
        }
        return RenderWitch(joints: worn.joints, facing: worn.facing, isHatWorn: false, isWandHeld: true,
                           discontinuityCount: worn.discontinuityCount,
                           freeHat: RenderFreeHat(joints: hat, facing: worn.facing, discontinuityCount: 1))
    }

    private func drawnWithHat(at cell: CellPosition, player: CellPosition? = nil,
                              columns: Int = WitchLayerTests.columns, rows: Int = WitchLayerTests.rows) -> WitchLayer {
        var layer = WitchLayer()
        layer.draw(witch(hatAt: cell, player: player), cameraX: camera.x, cameraY: camera.y,
                   columns: columns, rows: rows)
        return layer
    }

    /// Writes every texel that is not empty to its `composited` pixel, unlit.
    private func paint(_ picture: some PlacedPicture, onto image: inout [UInt8]) {
        for texel in 0..<(picture.pixels.count / 4) where picture.pixels[4 * texel + 3] != 0 {
            let x = picture.column * Self.side + texel % WitchRasterizer.width
            let y = picture.row * Self.side + texel / WitchRasterizer.width
            let pixel = 4 * (y * Self.columns * Self.side + x)
            for channel in 0..<3 { image[pixel + channel] = picture.pixels[4 * texel + channel] }
            image[pixel + 3] = 255
        }
    }

    /// The cells of a grid picture that are not empty.
    private func drawnCells(_ cells: [UInt8]) -> Set<Cell> {
        Set((0..<(Self.columns * Self.rows)).filter { cells[4 * $0 + 3] != 0 }
            .map { Cell(column: $0 % Self.columns, row: $0 / Self.columns) })
    }

    private func texels(of cell: Cell, in layer: some PlacedPicture) -> [Int] {
        let left = (cell.column - layer.column) * Self.side, top = (cell.row - layer.row) * Self.side
        guard (0..<WitchRasterizer.width).contains(left), (0..<WitchRasterizer.height).contains(top) else { return [] }
        return (top..<(top + Self.side)).flatMap { y in
            (left..<(left + Self.side)).map { y * WitchRasterizer.width + $0 }
        }
    }

    /// The grid cells she, or her hat, draws in, row by row.
    private func bodyCells(of layer: some PlacedPicture, atLeast count: Int = 20) throws -> [Cell] {
        let cells = (layer.row..<(layer.row + Self.span)).flatMap { row in
            (layer.column..<(layer.column + Self.span)).map { Cell(column: $0, row: row) }
        }.filter { cell in texels(of: cell, in: layer).contains { layer.pixels[4 * $0 + 3] != 0 } }
        return try XCTUnwrap(cells.count >= count ? cells : nil)
    }

    /// A cell in which she covers some texels and leaves others empty.
    private func mixedCell(of layer: some PlacedPicture, atLeast count: Int = 20) throws -> Cell {
        try XCTUnwrap(try bodyCells(of: layer, atLeast: count).first { cell in
            (6...12).contains(texels(of: cell, in: layer).filter { layer.pixels[4 * $0 + 3] != 0 }.count)
        })
    }

    private func worldCell(_ cell: Cell) -> CellPosition {
        CellPosition(x: cell.column + camera.x - Self.columns / 2, y: Self.rows / 2 - 1 - cell.row + camera.y)
    }

    private func emptied(_ cells: Set<Cell>, of layer: some PlacedPicture) -> [UInt8] {
        var pixels = layer.pixels
        for cell in cells {
            for texel in texels(of: cell, in: layer) {
                for byte in 0..<4 { pixels[4 * texel + byte] = 0 }
            }
        }
        return pixels
    }

    private func blended(_ cells: Set<Cell>, _ rgb: [UInt8], alpha: Int, over source: [UInt8],
                         of layer: some PlacedPicture) -> [UInt8] {
        var pixels = source
        for cell in cells {
            for texel in texels(of: cell, in: layer) where source[4 * texel + 3] != 0 {
                for channel in 0..<3 {
                    let below = Int(source[4 * texel + channel])
                    pixels[4 * texel + channel] = UInt8((Int(rgb[channel]) * alpha + below * (255 - alpha)) / 255)
                }
            }
        }
        return pixels
    }

    /// Six empty layers, with `rgba` at the given cells of some.
    private func layers(_ drawn: [Int: (cells: Set<Cell>, rgba: [UInt8])]) -> [LayerOutput] {
        (0...5).map { index in
            var pixels = [UInt8](repeating: 0, count: Self.columns * Self.rows * 4)
            if let (cells, rgba) = drawn[index] {
                for cell in cells {
                    let start = 4 * (cell.row * Self.columns + cell.column)
                    pixels.replaceSubrange(start..<(start + 4), with: rgba)
                }
            }
            return LayerOutput(pixels: pixels)
        }
    }

    private func applyFlash(_ flash: BlastFlash, tick: UInt64, to cells: inout [UInt8]) -> BlastFlashCoverage? {
        FixturePixels.applyBlastFlash(flash, frameTick: tick, to: &cells, columns: Self.columns, rows: Self.rows,
                                      cameraX: camera.x, cameraY: camera.y)
    }

    private func light(_ level: UInt8, columns: Int = WitchLayerTests.columns,
                       rows: Int = WitchLayerTests.rows) -> [UInt8] {
        [UInt8](repeating: level, count: columns * rows * 4)
    }

    /// Four output pixels per cell, one per texel, over a background of 7s.
    private func composited(_ layer: WitchLayer, light: [UInt8], ambient: Float) -> [UInt8] {
        let width = Self.columns * Self.side, height = Self.rows * Self.side
        var image = [UInt8](repeating: 7, count: width * height * 4)
        layer.composite(onto: &image, width: width, height: height, lightMap: light, ambient: ambient)
        return image
    }

    /// Calls `body(texel, pixel)` for each visible texel and its `composited` pixel.
    private func forEachTexel(of layer: WitchLayer, _ body: (Int, Int) -> Void) {
        let width = Self.columns * Self.side, height = Self.rows * Self.side
        for texelY in 0..<WitchRasterizer.height {
            for texelX in 0..<WitchRasterizer.width {
                let x = layer.column * Self.side + texelX, y = layer.row * Self.side + texelY
                guard (0..<width).contains(x), (0..<height).contains(y) else { continue }
                body(texelY * WitchRasterizer.width + texelX, y * width + x)
            }
        }
    }

    /// The columns and rows of the picture that no output pixel samples.
    private func droppedTexels(_ layer: WitchLayer, scale: Double, columns: Int,
                               rows: Int) -> (columns: [Int], rows: [Int]) {
        let width = Int((Double(columns) * scale).rounded()), height = Int((Double(rows) * scale).rounded())
        let middleX = Int(Double(layer.column + Self.span / 2) * scale)
        let middleY = Int(Double(layer.row + Self.span / 2) * scale)
        let drawnColumns = Set((0..<width).compactMap {
            layer.texel(atX: $0, y: middleY, width: width, height: height).map { $0 % WitchRasterizer.width }
        })
        let drawnRows = Set((0..<height).compactMap {
            layer.texel(atX: middleX, y: $0, width: width, height: height).map { $0 / WitchRasterizer.width }
        })
        return ((0..<WitchRasterizer.width).filter { !drawnColumns.contains($0) },
                (0..<WitchRasterizer.height).filter { !drawnRows.contains($0) })
    }

    // MARK: - Hazard helpers

    /// The box of a player at `position` and two cells around it.
    private func around(_ position: CellPosition) -> [CellPosition] {
        ((position.y - 2)..<(position.y + FixtureCharacter.height + 2)).flatMap { y in
            ((position.x - 2)..<(position.x + FixtureCharacter.width + 2)).map { CellPosition(x: $0, y: y) }
        }
    }

    private func snapshot(_ cells: [(position: CellPosition, material: Material, isBurning: Bool)],
                          without missing: ChunkPosition? = nil) -> SimulationSnapshot {
        var materials: [ChunkPosition: [Material]] = [:]
        var thermal: [ChunkPosition: [ThermalCellState]] = [:]
        for cell in cells {
            let (chunk, index) = SimulationGrid.locate(cell.position)
            guard chunk != missing else { continue }
            materials[chunk, default: Array(repeating: .empty, count: SimulationGrid.cellCount)][index] = cell.material
            thermal[chunk, default: Array(repeating: .zero, count: SimulationGrid.cellCount)][index].isBurning
                = cell.isBurning
        }
        let chunks = materials.map { ChunkSnapshot(position: $0.key, cells: $0.value, thermalStates: thermal[$0.key]) }
        return SimulationSnapshot(tick: 4, seed: 1, randomState: 1, chunks: chunks,
                                  blastFlash: BlastFlash(cells: [], tick: 0), projectiles: [], debris: [],
                                  rigidBodies: [])
    }

    /// Every resident cell of the world is asked, chunk by chunk.
    private func markedByChunkWalk(in snapshot: SimulationSnapshot, player: CellPosition,
                                   camera: CellPosition) -> [[Int]] {
        var marks: [[Int]] = []
        for chunk in snapshot.fullChunks {
            for (index, material) in chunk.cells.enumerated() where material != .empty {
                let worldX = chunk.position.x * Simulation.chunkWidth + index % Simulation.chunkWidth
                let worldY = chunk.position.y * Simulation.chunkWidth + index / Simulation.chunkWidth
                let x = worldX - camera.x + Self.columns / 2
                let y = Self.rows / 2 - 1 - worldY + camera.y
                guard (0..<Self.columns).contains(x), (0..<Self.rows).contains(y),
                      PlayerOverlay.isMarkCell(material: material, isBurning: chunk.thermalStates[index].isBurning,
                                               worldX: worldX, worldY: worldY, player: player) else { continue }
                marks.append([y * Self.columns + x, (worldX ^ worldY) & 1])
            }
        }
        return marks.sorted { $0[0] < $1[0] }
    }

    /// The marks as (pixel index, parity), sorted, once they equal the chunk walk's.
    @discardableResult
    private func assertMarks(in snapshot: SimulationSnapshot, player: CellPosition, camera: CellPosition,
                             _ message: String, line: UInt = #line) -> [[Int]] {
        let marks = PlayerOverlay.hazardMarks(in: snapshot, player: player, cameraX: camera.x, cameraY: camera.y,
                                              columns: Self.columns, rows: Self.rows)
            .map { [$0.index, $0.parity] }.sorted { $0[0] < $1[0] }
        XCTAssertEqual(marks, markedByChunkWalk(in: snapshot, player: player, camera: camera), message, line: line)
        return marks
    }
}
