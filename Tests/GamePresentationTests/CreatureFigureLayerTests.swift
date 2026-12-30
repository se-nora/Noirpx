import WorldTestSupport
import XCTest
@testable import GamePresentation
@testable import SimulationCore

/// The creatures' pictures on the cell grid: how figures are cut into windows,
/// which windows are kept, what is in front of them and how they reach the image.
final class CreatureFigureLayerTests: XCTestCase {
    private typealias Pictures = CreatureFigurePictures

    private static let side = FigureCanvas.pixelsPerCell
    private static let columns = 60
    private static let rows = 44
    private static let width = columns * side
    private static let height = rows * side
    private static let camera = CellPosition(x: -30, y: -85)

    // MARK: - Windows

    /// The view cuts 0 to 13 cells off a worm, and the first tile starts at the cut:
    /// the tiles lie in every possible way over the rest of it.
    func testAWormLooksTheSameHoweverItIsCutIntoWindows() throws {
        for kind in [Creature.Kind.smallWorm, .largeWorm] {
            for facing in [1, -1] {
                for isBent in [false, true] {
                    let worm = try creature(kind, at: Self.camera, facing: facing, isBent: isBent)
                    let reach = CreatureFigurePlan.plan(for: kind).cells(around: worm.joints)
                    for cut in 0..<14 {
                        // The lower left cell of the view is `cut` cells right of and above the reach's.
                        let camera = CellPosition(x: reach.minX + cut + Self.columns / 2,
                                                  y: reach.minY + cut + Self.rows / 2)
                        let layer = drawn([worm], camera: camera)
                        let name = "\(kind) facing \(facing), bent \(isBent), cut by \(cut)"
                        let expected = rasterized([worm], camera: camera, margin: cut)
                        XCTAssertTrue(image(of: layer) == expected, name)
                        XCTAssertEqual(paintedTexels(of: layer), painted(expected).count, "a pixel is in two windows: \(name)")
                        if cut == 0 {
                            let whole = Pictures.draw(worm).painted.count
                            XCTAssertEqual(painted(expected).count, whole, "all of it is in view: \(name)")
                            if kind == .largeWorm { XCTAssertGreaterThan(layer.windows.count, 1, name) }
                        }
                    }
                }
            }
        }
    }

    func testEveryKindIsDrawnAsItsRasterizerDrawsIt() throws {
        for kind in Creature.Kind.allCases {
            for act in Pictures.Act.allCases {
                guard let source = Pictures.creature(kind, act, facing: -1, at: Self.camera) else { continue }
                let creature = try XCTUnwrap(Pictures.published(source))
                let layer = drawn([creature])
                XCTAssertTrue(image(of: layer) == rasterized([creature]), "\(kind) \(act)")
                if source.segmentedBody == nil { XCTAssertEqual(layer.windows.count, 1, "\(kind) \(act)") }
            }
        }
    }

    /// The path from the hit to the picture: a corpse keeps the flash that
    /// killed it, but is not drawn white.
    func testACreatureKilledInARunIsDrawnDying() throws {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let spawn = base.world.spawn
        var run = CaveRun(
            seed: base.seed, size: base.size, world: base.world,
            character: FixtureCharacter(position: CellPosition(x: spawn.x + 200, y: spawn.y - 200)),
            outcome: .playing, simulation: base.simulation, fallLimit: base.fallLimit,
            creatures: [Creature(id: 1, kind: .crawler, position: spawn)], nextCreatureId: 2
        )
        while run.creatures[0].alive {
            let position = run.creatures[0].position
            let path = [position, CellPosition(x: position.x + 1, y: position.y)]
            run.testInjectDamage(projectilePaths: [(projectileId: 1, cells: path, damageType: .physical, damageBonus: 0, owner: .player)],
                                 explosions: [])
            run.advanceCreatures()
        }
        XCTAssertEqual(run.creatures[0].hitFlashTicksRemaining, Creature.hitFlashDurationTicks)

        var tracking = CreatureAnimationTracking()
        let snapshot = run.simulation.snapshot
        let frame = RenderFrameBuilder.make(
            snapshot: snapshot, character: run.character, witch: nil, creatures: run.creatures,
            blastFlash: snapshot.blastFlash, projectileSnapshots: snapshot.projectiles,
            debrisSnapshots: snapshot.debris, rigidBodySnapshots: snapshot.rigidBodies,
            animationTracking: &tracking
        )
        XCTAssertEqual(frame.creatures.map(\.animationState), [.death])

        let layer = drawn(frame.creatures, camera: run.creatures[0].position)
        XCTAssertGreaterThan(paintedTexels(of: layer), 0)
        let pixels = layer.pixels(slot: 0)
        XCTAssertFalse(stride(from: 0, to: pixels.count, by: 4).contains { start in
            pixels[start + 3] != 0 && pixels[start..<start + 3].allSatisfy { $0 == 255 }
        }, "a corpse is not white")
    }

    /// A worm in the shape of an L leaves the tile opposite its corner empty.
    func testATileWithNothingInItGetsNoWindow() throws {
        let worm = try creature(.largeWorm, at: Self.camera, isBent: true)
        let reach = CreatureFigurePlan.plan(for: .largeWorm).cells(around: worm.joints)
        let layer = drawn([worm])
        let tiles = ((reach.width + 13) / 14) * ((reach.height + 13) / 14)
        XCTAssertLessThan(layer.windows.count, tiles)
        XCTAssertTrue(layer.windows.indices.allSatisfy { !isEmpty(layer.pixels(slot: $0)) })
        XCTAssertTrue(image(of: layer) == rasterized([worm]))
    }

    /// A creature that leaves the view cell by cell over each edge.
    func testOnlyWhatIsInTheViewGetsAWindow() throws {
        let left = Self.camera.x - Self.columns / 2, bottom = Self.camera.y - Self.rows / 2
        for kind in [Creature.Kind.crawler, .largeWorm] {
            for step in [SIMD2(-1, 0), SIMD2(1, 0), SIMD2(0, -1), SIMD2(0, 1)] {
                var visible = 0, partial = 0, hidden = 0
                for distance in 10..<60 {
                    let position = CellPosition(x: Self.camera.x + step.x * distance, y: Self.camera.y + step.y * distance)
                    let creature = try creature(kind, at: position)
                    let reach = CreatureFigurePlan.plan(for: kind).cells(around: creature.joints)
                    let layer = drawn([creature])
                    let expected = rasterized([creature])
                    let name = "\(kind) \(step) \(distance)"
                    XCTAssertTrue(image(of: layer) == expected, name)
                    if reach.maxX < left || reach.minX >= left + Self.columns
                        || reach.maxY < bottom || reach.minY >= bottom + Self.rows {
                        XCTAssertEqual(layer.windows.count, 0, name)
                        hidden += 1
                    }
                    let share = painted(expected).count
                    if share == Pictures.draw(creature).painted.count {
                        visible += 1
                    } else if share > 0 {
                        partial += 1
                    }
                }
                XCTAssertGreaterThan(visible, 0, "\(kind) \(step)")
                XCTAssertGreaterThan(partial, 0, "\(kind) \(step)")
                XCTAssertGreaterThan(hidden, 0, "\(kind) \(step)")
            }
        }
    }

    func testSlotsFollowTheIdsWhateverTheOrderOfTheInput() throws {
        let kinds: [Creature.Kind] = [.crawler, .largeWorm, .basher, .hexmage, .smallWorm, .minion]
        // They overlap, so the order also decides what is seen.
        let creatures = try kinds.enumerated().map { index, kind in
            try creature(kind, id: UInt64(10 * index + 3), at: CellPosition(x: Self.camera.x + 3 * index, y: Self.camera.y))
        }
        let ascending = drawn(creatures)
        var slot = 0
        for creature in creatures {
            let alone = drawn([creature])
            for own in alone.windows.indices {
                XCTAssertEqual(position(ascending, slot), position(alone, own), "\(creature.kind)")
                XCTAssertTrue(ascending.pixels(slot: slot) == alone.pixels(slot: own), "\(creature.kind)")
                slot += 1
            }
        }
        XCTAssertEqual(slot, ascending.windows.count)

        let light = [UInt8](repeating: 255, count: Self.columns * Self.rows * 4)
        let expected = composited(ascending, light: light, ambient: 0)
        for order in [[5, 4, 3, 2, 1, 0], [2, 0, 5, 1, 4, 3], [1, 2, 3, 4, 5, 0]] {
            let layer = drawn(order.map { creatures[$0] })
            assertSame(layer, ascending, "\(order)")
            XCTAssertTrue(composited(layer, light: light, ambient: 0) == expected, "\(order)")
        }
    }

    func testWindowsBeyondTheLimitAreCountedAndNotDrawn() throws {
        let limit = CreatureFigureLayer.maximumWindowCount
        let creatures = try (0..<(limit + 7)).map { index in
            try creature(.crawler, id: UInt64(index), at: CellPosition(x: Self.camera.x + index % 20, y: Self.camera.y))
        }
        var layer = drawn(creatures.reversed())
        XCTAssertEqual(layer.windows.count, limit)
        XCTAssertEqual(layer.droppedCount, 7)
        assertSame(layer, drawn(Array(creatures.prefix(limit))), "the highest ids are left out")

        draw(Array(creatures.prefix(limit)), into: &layer)
        XCTAssertEqual(layer.windows.count, limit)
        XCTAssertEqual(layer.droppedCount, 0)
    }

    /// Everything a draw can leave behind: more windows, hidden and blended cells,
    /// another camera, dropped windows.
    func testADrawShowsNothingOfTheOneBefore() throws {
        let worm = try creature(.largeWorm, id: 4, at: Self.camera)
        let walker = try creature(.basher, id: 2, at: CellPosition(x: Self.camera.x + 8, y: Self.camera.y + 5))
        let all = [Int](0..<Self.columns * Self.rows)
        var layer = CreatureFigureLayer()
        for creatures in [[worm, walker], [walker], [], [worm], [walker, worm]] {
            draw(creatures, into: &layer)
            assertSame(layer, drawn(creatures), "\(creatures.map(\.kind))")
            layer.applyFlash(coverage(of: all))
            layer.hideOpaqueCells(of: cells { $0.isMultiple(of: 2) ? 255 : 0 })
            layer.hideExitDashes(boundaryRow: Self.camera.y, tick: 0)
        }
        layer.draw([worm, walker], cameraX: 0, cameraY: 0, columns: 20, rows: 20)
        XCTAssertEqual(layer.windows.count, 0, "out of view of another camera")
        XCTAssertTrue(image(of: layer) == rasterized([]))
    }

    // MARK: - What is in front of them

    func testAnOpaqueCellHidesAndATranslucentOneDoesNot() throws {
        let (layer, before) = try severalWindows()
        let alphas: [UInt8] = [255, 0, 254, 128, 1]
        var covered = layer
        covered.hideOpaqueCells(of: cells { alphas[$0 % 5] })
        let hidden = (0..<Self.columns * Self.rows).filter { $0 % 5 == 0 }
        let expected = emptied(hidden, of: before)
        XCTAssertNotEqual(expected, before)
        XCTAssertTrue(image(of: covered) == expected)

        var single = layer
        for cell in hidden { single.hide(column: cell % Self.columns, row: cell / Self.columns) }
        XCTAssertTrue(image(of: single) == expected, "cell by cell")
        single.hide(column: -1, row: 0)
        single.hide(column: 0, row: Self.rows)
        XCTAssertTrue(image(of: single) == expected, "cells outside the grid")
    }

    func testTheFlashBlendsOntoEveryWindowItCovers() throws {
        let (layer, before) = try severalWindows()
        let flashed = (0..<Self.columns * Self.rows).filter { $0 % 3 == 0 }
        let coverage = coverage(of: flashed)
        XCTAssertLessThan(coverage.alpha, 255)
        var covered = layer
        covered.applyFlash(coverage)

        var expected = before
        let color = FixturePixels.blastFlashColor
        for pixel in pixels(of: flashed) where before[4 * pixel + 3] != FigureCanvas.emptyAlpha {
            for channel in 0..<3 {
                let flash = UInt8(color >> UInt32(8 * channel) & 255)
                expected[4 * pixel + channel] = RenderGraph.sourceOver(flash, onto: before[4 * pixel + channel],
                                                                       alpha: coverage.alpha)
            }
        }
        XCTAssertNotEqual(expected, before)
        XCTAssertTrue(image(of: covered) == expected)

        var untouched = layer
        untouched.applyFlash(nil)
        assertSame(untouched, layer, "no flash")
    }

    func testExitDashesHideTheCellsTheMarkerDraws() throws {
        let (layer, before) = try severalWindows()
        for tick in [0, 8, 24] as [UInt64] {
            var marker = [UInt8](repeating: 0, count: Self.columns * Self.rows * 4)
            ExitBandMarker.draw(into: &marker, columns: Self.columns, rows: Self.rows, boundaryRow: Self.camera.y,
                                tick: tick, cameraX: Self.camera.x, cameraY: Self.camera.y)
            let dashes = (0..<Self.columns * Self.rows).filter { marker[4 * $0 + 3] == 255 }
            let expected = emptied(dashes, of: before)
            XCTAssertNotEqual(expected, before)
            var covered = layer
            covered.hideExitDashes(boundaryRow: Self.camera.y, tick: tick)
            XCTAssertTrue(image(of: covered) == expected, "tick \(tick)")
        }
        var untouched = layer
        untouched.hideExitDashes(boundaryRow: nil, tick: 0)
        untouched.hideExitDashes(boundaryRow: 500, tick: 0)
        assertSame(untouched, layer, "no exit row in view")
    }

    // MARK: - Light

    /// Light and ambient reach every pixel; one that glows keeps at least the floor.
    func testCompositeLightsThePicturesAndKeepsTheGlow() throws {
        let creatures = try Creature.Kind.allCases.enumerated().map { index, kind in
            try creature(kind, id: UInt64(index), at: CellPosition(x: Self.camera.x - 25 + 10 * (index % 6),
                                                                   y: Self.camera.y - 18 + 10 * (index / 6)))
        }
        let layer = drawn(creatures)
        // Later slots cover earlier ones, as in `rasterized`.
        let figures = rasterized(creatures)
        var glowing = 0, lit = 0
        for (level, ambient) in [(UInt8(0), Float(0)), (51, 0.25), (204, 0)] {
            let result = composited(layer, light: [UInt8](repeating: level, count: Self.columns * Self.rows * 4),
                                    ambient: ambient)
            var expected = [UInt8](repeating: 7, count: result.count)
            // The light is a weighted mean in Float, which can round to the next byte.
            for pixel in 0..<Self.width * Self.height where figures[4 * pixel + 3] != FigureCanvas.emptyAlpha {
                let isGlow = figures[4 * pixel + 3] == FigureCanvas.glowAlpha
                if isGlow { glowing += 1 } else { lit += 1 }
                let light = isGlow ? max(Float(level) / 255, LightingPass.selfLightFloor) : Float(level) / 255
                for channel in 0..<3 {
                    expected[4 * pixel + channel] = FixturePixels.lit(figures[4 * pixel + channel], light: light,
                                                                      ambient: ambient)
                }
                expected[4 * pixel + 3] = 255
            }
            let farthest = zip(result, expected).map { abs(Int($0) - Int($1)) }.max()
            XCTAssertLessThanOrEqual(try XCTUnwrap(farthest), 1, "light \(level), ambient \(ambient)")
        }
        XCTAssertGreaterThan(glowing, 0)
        XCTAssertGreaterThan(lit, 0)
    }

    // MARK: - Helpers

    /// `isBent` lays the body of a worm in an L: half of it level behind the head,
    /// the rest straight down.
    private func creature(_ kind: Creature.Kind, id: UInt64 = 1, at position: CellPosition, facing: Int = 1,
                          isBent: Bool = false) throws -> RenderCreature {
        var source = try XCTUnwrap(Pictures.creature(kind, .idle, facing: facing, at: position))
        if isBent, let count = source.segmentedBody?.segments.count {
            source.segmentedBody = Creature.SegmentedBody(segments: (0..<count).map { index in
                Creature.WormSegment(position: CellPosition(x: position.x - facing * min(index, count / 2) * 2,
                                                            y: position.y - max(index - count / 2, 0) * 2))
            })
        }
        let published = try XCTUnwrap(Pictures.published(source))
        return RenderCreature(id: id, position: published.position, kind: kind, velocity: published.velocity,
                              animationState: published.animationState,
                              animationEntryTick: published.animationEntryTick, facing: published.facing,
                              hitFlashTicks: published.hitFlashTicks, joints: published.joints,
                              isFrozen: published.isFrozen)
    }

    /// A worm in more than one window, and its image.
    private func severalWindows() throws -> (layer: CreatureFigureLayer, image: [UInt8]) {
        let layer = drawn([try creature(.largeWorm, at: Self.camera)])
        XCTAssertGreaterThan(layer.windows.count, 1)
        return (layer, image(of: layer))
    }

    private func draw(_ creatures: [RenderCreature], into layer: inout CreatureFigureLayer,
                      camera: CellPosition = CreatureFigureLayerTests.camera) {
        layer.draw(creatures, cameraX: camera.x, cameraY: camera.y, columns: Self.columns, rows: Self.rows)
    }

    private func drawn(_ creatures: [RenderCreature],
                       camera: CellPosition = CreatureFigureLayerTests.camera) -> CreatureFigureLayer {
        var layer = CreatureFigureLayer()
        draw(creatures, into: &layer, camera: camera)
        return layer
    }

    private func position(_ layer: CreatureFigureLayer, _ slot: Int) -> SIMD2<Int> {
        SIMD2(layer.windows[slot].column, layer.windows[slot].row)
    }

    private func assertSame(_ first: CreatureFigureLayer, _ second: CreatureFigureLayer, _ message: String,
                            line: UInt = #line) {
        guard first.windows.count == second.windows.count else {
            return XCTFail("\(first.windows.count) windows, not \(second.windows.count): \(message)", line: line)
        }
        XCTAssertTrue(first.windows.indices.allSatisfy {
            position(first, $0) == position(second, $0) && first.pixels(slot: $0) == second.pixels(slot: $0)
        }, message, line: line)
    }

    private func isEmpty(_ pixels: [UInt8]) -> Bool {
        stride(from: 3, to: pixels.count, by: 4).allSatisfy { pixels[$0] == FigureCanvas.emptyAlpha }
    }

    /// The painted pixels of an image of the view.
    private func painted(_ image: [UInt8]) -> [Int] {
        (0..<image.count / 4).filter { image[4 * $0 + 3] != FigureCanvas.emptyAlpha }
    }

    /// Calls `body(slot texel start, view pixel)` for every painted texel in the view.
    private func forEachPaintedTexel(of layer: CreatureFigureLayer, _ body: ([UInt8], Int, Int) -> Void) {
        for slot in layer.windows.indices {
            let pixels = layer.pixels(slot: slot)
            let left = layer.windows[slot].column * Self.side, top = layer.windows[slot].row * Self.side
            for texel in 0..<pixels.count / 4 where pixels[4 * texel + 3] != FigureCanvas.emptyAlpha {
                let x = left + texel % FigureCanvas.width, y = top + texel / FigureCanvas.width
                guard (0..<Self.width).contains(x), (0..<Self.height).contains(y) else { continue }
                body(pixels, 4 * texel, y * Self.width + x)
            }
        }
    }

    private func paintedTexels(of layer: CreatureFigureLayer) -> Int {
        var count = 0
        forEachPaintedTexel(of: layer) { _, _, _ in count += 1 }
        return count
    }

    /// The view at one pixel per texel, the pictures laid over each other in slot order.
    private func image(of layer: CreatureFigureLayer) -> [UInt8] {
        var image = [UInt8](repeating: 0, count: Self.width * Self.height * 4)
        forEachPaintedTexel(of: layer) { pixels, start, pixel in
            for channel in 0..<4 { image[4 * pixel + channel] = pixels[start + channel] }
        }
        return image
    }

    /// The same view straight from the rasterizer, without the layer. `margin`
    /// moves the windows it is put together from.
    private func rasterized(_ creatures: [RenderCreature], camera: CellPosition = CreatureFigureLayerTests.camera,
                            margin: Int = 0) -> [UInt8] {
        var image = [UInt8](repeating: 0, count: Self.width * Self.height * 4)
        let left = Self.side * (camera.x - Self.columns / 2), top = Self.side * (camera.y + Self.rows / 2) - 1
        for creature in creatures {
            let picture = Pictures.draw(creature, margin: margin)
            for pixel in picture.painted {
                let x = picture.left + pixel.x - left, y = top - (picture.top - pixel.y)
                guard (0..<Self.width).contains(x), (0..<Self.height).contains(y) else { continue }
                let color = picture.rgba(column: pixel.x, row: pixel.y)
                for channel in 0..<4 { image[4 * (y * Self.width + x) + channel] = color[channel] }
            }
        }
        return image
    }

    /// A layer whose cells have the given alpha.
    private func cells(_ alpha: (Int) -> UInt8) -> LayerOutput {
        LayerOutput(pixels: (0..<Self.columns * Self.rows).flatMap { [200, 100, 50, alpha($0)] })
    }

    /// A flash over exactly these grid cells, late enough to be translucent.
    private func coverage(of cells: [Int]) -> BlastFlashCoverage {
        var bits = [UInt64](repeating: 0, count: (Self.columns * Self.rows + 63) / 64)
        for cell in cells { bits[cell / 64] |= 1 << UInt64(cell % 64) }
        return BlastFlashCoverage(bits: bits, columns: Self.columns, rows: Self.rows, alpha: 140)
    }

    /// The pixels of an image that lie in these grid cells.
    private func pixels(of cells: [Int]) -> [Int] {
        cells.flatMap { cell in
            (0..<Self.side * Self.side).map { index in
                let x = cell % Self.columns * Self.side + index % Self.side
                let y = cell / Self.columns * Self.side + index / Self.side
                return y * Self.width + x
            }
        }
    }

    private func emptied(_ cells: [Int], of image: [UInt8]) -> [UInt8] {
        var image = image
        for pixel in pixels(of: cells) {
            for channel in 0..<4 { image[4 * pixel + channel] = 0 }
        }
        return image
    }

    /// One output pixel per texel over a background of 7s.
    private func composited(_ layer: CreatureFigureLayer, light: [UInt8], ambient: Float) -> [UInt8] {
        var image = [UInt8](repeating: 7, count: Self.width * Self.height * 4)
        layer.composite(onto: &image, width: Self.width, height: Self.height, lightMap: light, ambient: ambient)
        return image
    }
}
