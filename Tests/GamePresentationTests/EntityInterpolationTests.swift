import XCTest
@testable import GamePresentation
import SimulationCore
import Foundation

final class EntityInterpolationTests: XCTestCase {
    private typealias Scene = InterpolationScene

    private static let alphas: [Float] = [0, 0.25, 0.5, 0.75, 1]

    // MARK: - Helpers

    /// The scene with the crawler at cell `x` (row 6) and the basher.
    private static func crawlerFrame(
        x: Int,
        tick: UInt64 = Scene.tick,
        hitFlashTicks: UInt8 = 0,
        cameraTarget: SIMD2<Float> = SIMD2<Float>(20, 10)
    ) -> RenderFrame {
        Scene.frame(
            tick: tick,
            creatures: [Scene.crawler(at: CellPosition(x: x, y: 6), hitFlashTicks: hitFlashTicks), Scene.basher],
            cameraTarget: cameraTarget
        )
    }

    /// The scene with the projectile at `position`.
    private static func projectileFrame(at position: FixedPoint, tick: UInt64 = Scene.tick) -> RenderFrame {
        Scene.frame(tick: tick, projectiles: [Scene.projectile(at: position)])
    }

    /// Screen column of world cell `x` under the scene camera.
    private static func screenColumn(cellX x: Int) -> Int {
        x - 20 + Scene.viewport.columns / 2
    }

    private static func alphaByte(_ pixels: [UInt8], column: Int, row: Int) -> UInt8 {
        pixels[(row * Scene.viewport.columns + column) * 4 + 3]
    }

    private static func brightness(_ pixels: [UInt8], column: Int, row: Int) -> Int {
        let index = (row * Scene.viewport.columns + column) * 4
        return Int(pixels[index]) + Int(pixels[index + 1]) + Int(pixels[index + 2])
    }

    private static func assertSameImage(
        _ drawn: (layers: [[UInt8]], unlit: [UInt8], lit: [UInt8]),
        _ reference: (layers: [[UInt8]], unlit: [UInt8], lit: [UInt8]),
        _ message: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for index in 0..<7 {
            XCTAssertTrue(drawn.layers[index] == reference.layers[index], "\(message): layer \(index)", file: file, line: line)
        }
        XCTAssertTrue(drawn.unlit == reference.unlit, "\(message): unlit composite", file: file, line: line)
        XCTAssertTrue(drawn.lit == reference.lit, "\(message): lit composite", file: file, line: line)
    }

    // MARK: - Context

    func testRenderContextDefaultAlphaIsOne() {
        XCTAssertEqual(RenderContext(viewport: Scene.viewport, frameIndex: 0).interpolationAlpha, 1)
    }

    // MARK: - Positions

    func testCreatureInterpolatesBetweenTicks() {
        let previous = Self.crawlerFrame(x: 10, tick: 9)
        let current = Self.crawlerFrame(x: 14)
        for (alpha, x) in zip(Self.alphas, 10...14) {
            let drawn = Scene.render(current, previous: previous, alpha: alpha)
            let reference = Scene.render(Self.crawlerFrame(x: x))
            XCTAssertTrue(drawn.layers[4] == reference.layers[4], "alpha \(alpha): creature layer")
            XCTAssertTrue(drawn.unlit == reference.unlit, "alpha \(alpha): unlit composite")
        }
        XCTAssertFalse(Scene.render(Self.crawlerFrame(x: 12)).layers[4] == Scene.render(current).layers[4],
                       "the midpoint reference must differ from the current tick")
    }

    func testProjectileInterpolatesInFixedPoint() {
        let previous = Self.projectileFrame(at: .fromCells(x: 10, y: 15), tick: 9)
        let current = Self.projectileFrame(at: .fromCells(x: 14, y: 15))
        for (alpha, x) in zip(Self.alphas, 10...14) {
            let drawn = Scene.render(current, previous: previous, alpha: alpha)
            let reference = Scene.render(Self.projectileFrame(at: .fromCells(x: x, y: 15)))
            XCTAssertTrue(drawn.layers[2] == reference.layers[2], "alpha \(alpha): projectile layer")
            XCTAssertTrue(drawn.unlit == reference.unlit, "alpha \(alpha): unlit composite")
        }

        let fractionalPrevious = Self.projectileFrame(at: FixedPoint(x: 10 * 256 + 128, y: 15 * 256), tick: 9)
        let fractionalCurrent = Self.projectileFrame(at: FixedPoint(x: 14 * 256 + 128, y: 15 * 256))
        let blended = EntityInterpolation.blend(previous: fractionalPrevious, current: fractionalCurrent, alpha: 0.5)
        XCTAssertEqual(blended.projectiles.first?.position, FixedPoint(x: 12 * 256 + 128, y: 15 * 256))
        XCTAssertEqual(blended.projectiles.first?.position.cell(), CellPosition(x: 12, y: 15))
        XCTAssertTrue(
            Scene.render(fractionalCurrent, previous: fractionalPrevious, alpha: 0.5).layers[2]
                == Scene.render(Self.projectileFrame(at: .fromCells(x: 12, y: 15))).layers[2]
        )
    }

    func testHitFlashFollowsInterpolatedSprite() {
        let flash = UInt8(Creature.hitFlashDurationTicks)
        let previous = Self.crawlerFrame(x: 10, tick: 9, hitFlashTicks: flash)
        let current = Self.crawlerFrame(x: 14, hitFlashTicks: flash)
        let drawn = Scene.render(current, previous: previous, alpha: 0.5).layers[4]
        XCTAssertTrue(drawn == Scene.render(Self.crawlerFrame(x: 12, hitFlashTicks: flash)).layers[4])

        let unflashed = Scene.render(Self.crawlerFrame(x: 12)).layers[4]
        let spriteColumns = Self.screenColumn(cellX: 12)..<Self.screenColumn(cellX: 16)
        var opaqueCount = 0
        for column in spriteColumns {
            for row in 0..<Scene.viewport.rows where Self.alphaByte(unflashed, column: column, row: row) > 0 {
                opaqueCount += 1
                XCTAssertGreaterThan(Self.brightness(drawn, column: column, row: row),
                                     Self.brightness(unflashed, column: column, row: row),
                                     "sprite pixel (\(column), \(row)) is not flashed")
            }
        }
        XCTAssertGreaterThan(opaqueCount, 0)

        let currentDrawn = Scene.render(current).layers[4]
        for cellX in [16, 17] {
            let column = Self.screenColumn(cellX: cellX)
            let rows = 0..<Scene.viewport.rows
            XCTAssertTrue(rows.allSatisfy { Self.alphaByte(drawn, column: column, row: $0) == 0 },
                          "cell column \(cellX) holds a flash at the current position")
            XCTAssertTrue(rows.contains { Self.alphaByte(currentDrawn, column: column, row: $0) > 0 },
                          "cell column \(cellX) must be covered at the current tick")
        }
    }

    func testCurrentAnimationStateKept() {
        let previous = Scene.frame(tick: 9, creatures: [
            Scene.crawler(at: CellPosition(x: 10, y: 6), animationState: .walk, facing: 1), Scene.basher
        ])
        let currentCrawler = Scene.crawler(
            at: CellPosition(x: 14, y: 6), velocity: SIMD2<Int32>(4, 0), animationState: .attack, facing: -1)
        let current = Scene.frame(creatures: [currentCrawler, Scene.basher])

        let blended = EntityInterpolation.blend(previous: previous, current: current, alpha: 0.5)
        let creature = blended.creatures[0]
        XCTAssertEqual(creature.position, CellPosition(x: 12, y: 6))
        XCTAssertEqual(creature.animationState, .attack)
        XCTAssertEqual(creature.facing, -1)
        XCTAssertEqual(creature.velocity, SIMD2<Int32>(4, 0))
        XCTAssertEqual(creature.hitFlashTicks, currentCrawler.hitFlashTicks)

        let reference = Scene.frame(creatures: [currentCrawler.moved(to: CellPosition(x: 12, y: 6)), Scene.basher])
        XCTAssertTrue(Scene.render(current, previous: previous, alpha: 0.5).layers[4] == Scene.render(reference).layers[4])
    }

    // MARK: - Spawn and removal

    func testSpawnedEntityDrawsAtCurrent() {
        let previous = Scene.frame(tick: 9)
        let current = Scene.frame(
            creatures: [Scene.crawler(), Scene.basher, Scene.crawler(id: 30, at: CellPosition(x: 14, y: 6))],
            projectiles: [Scene.projectile(), Scene.projectile(id: 31, at: .fromCells(x: 10, y: 4))]
        )
        let reference = Scene.render(current)
        for alpha: Float in [0, 0.5, 1] {
            Self.assertSameImage(Scene.render(current, previous: previous, alpha: alpha), reference, "alpha \(alpha)")
        }
    }

    func testSpawnedEntityDrawsAtCurrentWhileMatchedEntitiesMove() {
        let previous = Scene.frame(
            tick: 9,
            creatures: [Scene.crawler(at: CellPosition(x: 10, y: 6)), Scene.basher],
            projectiles: [Scene.projectile(at: .fromCells(x: 10, y: 15))]
        )
        let spawnedCreature = Scene.crawler(id: 30, at: CellPosition(x: 24, y: 8))
        let spawnedProjectile = Scene.projectile(id: 31, at: .fromCells(x: 12, y: 4))
        let current = Scene.frame(
            creatures: [Scene.crawler(at: CellPosition(x: 14, y: 6)), Scene.basher, spawnedCreature],
            projectiles: [Scene.projectile(at: .fromCells(x: 14, y: 15)), spawnedProjectile]
        )
        let reference = Scene.frame(
            creatures: [Scene.crawler(at: CellPosition(x: 12, y: 6)), Scene.basher, spawnedCreature],
            projectiles: [Scene.projectile(at: .fromCells(x: 12, y: 15)), spawnedProjectile]
        )
        Self.assertSameImage(Scene.render(current, previous: previous, alpha: 0.5), Scene.render(reference), "moving matches, spawn")
    }

    func testRemovedEntityLeavesNoGhost() {
        let previous = Scene.frame(
            tick: 9,
            creatures: [Scene.crawler(), Scene.basher, Scene.crawler(id: 30, at: CellPosition(x: 14, y: 6))],
            projectiles: [Scene.projectile(), Scene.projectile(id: 31, at: .fromCells(x: 10, y: 4))]
        )
        let current = Scene.frame()
        let reference = Scene.render(current)
        for alpha: Float in [0, 0.5, 1] {
            Self.assertSameImage(Scene.render(current, previous: previous, alpha: alpha), reference, "alpha \(alpha)")
        }
    }

    // MARK: - Matching and thresholds

    func testTeleportThresholdBothSides() {
        let origin = CellPosition(x: 0, y: 0)
        for sign in [1, -1] {
            for (delta, expected) in [(4, 2), (32, 16)] {
                XCTAssertEqual(
                    EntityInterpolation.blendedCell(from: origin, to: CellPosition(x: sign * delta, y: 0), alpha: 0.5),
                    CellPosition(x: sign * expected, y: 0))
                XCTAssertEqual(
                    EntityInterpolation.blendedCell(from: origin, to: CellPosition(x: 0, y: sign * delta), alpha: 0.5),
                    CellPosition(x: 0, y: sign * expected))
                XCTAssertEqual(
                    EntityInterpolation.blendedPoint(
                        from: FixedPoint(x: 0, y: 0), to: FixedPoint(x: Int32(sign * delta * 256), y: 0), alpha: 0.5),
                    FixedPoint(x: Int32(sign * expected * 256), y: 0))
                XCTAssertEqual(
                    EntityInterpolation.blendedPoint(
                        from: FixedPoint(x: 0, y: 0), to: FixedPoint(x: 0, y: Int32(sign * delta * 256)), alpha: 0.5),
                    FixedPoint(x: 0, y: Int32(sign * expected * 256)))
            }
            XCTAssertNil(EntityInterpolation.blendedCell(from: origin, to: CellPosition(x: sign * 33, y: 0), alpha: 0.5))
            XCTAssertNil(EntityInterpolation.blendedCell(from: origin, to: CellPosition(x: 0, y: sign * 33), alpha: 0.5))
            for raw in [sign * (32 * 256 + 1), sign * 33 * 256] {
                XCTAssertNil(EntityInterpolation.blendedPoint(
                    from: FixedPoint(x: 0, y: 0), to: FixedPoint(x: Int32(raw), y: 0), alpha: 0.5))
                XCTAssertNil(EntityInterpolation.blendedPoint(
                    from: FixedPoint(x: 0, y: 0), to: FixedPoint(x: 0, y: Int32(raw)), alpha: 0.5))
            }
        }
        XCTAssertNil(EntityInterpolation.blendedCell(
            from: CellPosition(x: Int.min, y: 0), to: CellPosition(x: Int.max, y: 0), alpha: 0.5))

        // Through the frame: a 33-cell jump draws at the current tick, a 32-cell one glides.
        let current = Scene.frame(
            creatures: [Scene.crawler(at: CellPosition(x: 14, y: 6))],
            projectiles: [Scene.projectile(at: .fromCells(x: 14, y: 15))])
        let teleported = Scene.frame(
            tick: 9,
            creatures: [Scene.crawler(at: CellPosition(x: 14 - 33, y: 6))],
            projectiles: [Scene.projectile(at: .fromCells(x: 14, y: 15 + 33))])
        XCTAssertEqual(EntityInterpolation.blend(previous: teleported, current: current, alpha: 0.5), current)
        let glided = Scene.frame(
            tick: 9,
            creatures: [Scene.crawler(at: CellPosition(x: 14 - 32, y: 6))],
            projectiles: [Scene.projectile(at: .fromCells(x: 14, y: 15 + 32))])
        let blended = EntityInterpolation.blend(previous: glided, current: current, alpha: 0.5)
        XCTAssertEqual(blended.creatures[0].position, CellPosition(x: -2, y: 6))
        XCTAssertEqual(blended.projectiles[0].position, .fromCells(x: 14, y: 31))
    }

    func testStaleOrMismatchedPreviousDrawsAtCurrent() {
        let current = Scene.frame()
        for tick: UInt64 in [10, 11] {
            let stale = Scene.shifted(current, dx: -3, dy: 2, tick: tick)
            XCTAssertEqual(EntityInterpolation.blend(previous: stale, current: current, alpha: 0.5), current,
                           "previous tick \(tick)")
        }

        let kindMismatch = Scene.frame(tick: 9, creatures: [
            Scene.crawler(at: CellPosition(x: 5, y: 6), kind: .scuttler), Scene.basher
        ])
        XCTAssertEqual(EntityInterpolation.blend(previous: kindMismatch, current: current, alpha: 0.5), current,
                       "creature kind mismatch")

        let blueprints = RecipeRegistry.blueprintById.keys.sorted()
        XCTAssertGreaterThan(blueprints.count, 1)
        let blueprintMismatch = Scene.frame(tick: 9, projectiles: [
            Scene.projectile(at: .fromCells(x: 15, y: 15), blueprintId: blueprints[1])
        ])
        XCTAssertEqual(EntityInterpolation.blend(previous: blueprintMismatch, current: current, alpha: 0.5), current,
                       "projectile blueprint mismatch")

        // A new level restarts ids: id 7 was a basher and id 8 a crawler, 20 cells away.
        let previousLevel = Scene.frame(tick: 9, creatures: [
            Scene.crawler(id: Scene.crawlerId, at: Scene.basherPosition, kind: .basher),
            Scene.crawler(id: Scene.basherId, at: Scene.crawlerPosition, kind: .crawler)
        ])
        XCTAssertEqual(EntityInterpolation.blend(previous: previousLevel, current: current, alpha: 0.5), current,
                       "level change with reused ids")
        Self.assertSameImage(Scene.render(current, previous: previousLevel, alpha: 0.5), Scene.render(current),
                             "level change with reused ids")
    }

    func testOffsetRoundingIsMonotonicAndExact() {
        for delta in -40...40 {
            XCTAssertEqual(EntityInterpolation.offset(delta: delta, alpha: 0), 0)
            XCTAssertEqual(EntityInterpolation.offset(delta: delta, alpha: 1), delta)
            var last = 0
            for step in 0...256 {
                let offset = EntityInterpolation.offset(delta: delta, alpha: Float(step) / 256)
                if delta >= 0 {
                    XCTAssertGreaterThanOrEqual(offset, last, "delta \(delta), step \(step)")
                } else {
                    XCTAssertLessThanOrEqual(offset, last, "delta \(delta), step \(step)")
                }
                XCTAssertEqual(offset, -EntityInterpolation.offset(delta: -delta, alpha: Float(step) / 256))
                last = offset
            }
        }
        XCTAssertEqual(EntityInterpolation.offset(delta: 1, alpha: 0.5), 1)
        XCTAssertEqual(EntityInterpolation.offset(delta: -1, alpha: 0.5), -1)
        // From -10 toward -14 at alpha 0.25: delta -4, offset -1, drawn at -11.
        XCTAssertEqual(EntityInterpolation.offset(delta: -4, alpha: 0.25), -1)
        XCTAssertEqual(
            EntityInterpolation.blendedCell(from: CellPosition(x: -10, y: 0), to: CellPosition(x: -14, y: 0), alpha: 0.25),
            CellPosition(x: -11, y: 0))
        XCTAssertEqual(EntityInterpolation.offset(delta: -10, alpha: 0.25), -3)
    }

    func testAlphaClamp() {
        XCTAssertEqual(EntityInterpolation.clampedAlpha(.nan), 1)
        XCTAssertEqual(EntityInterpolation.clampedAlpha(-0.5), 0)
        XCTAssertEqual(EntityInterpolation.clampedAlpha(1.5), 1)
        XCTAssertEqual(EntityInterpolation.clampedAlpha(0.25), 0.25)

        let previous = Self.crawlerFrame(x: 10, tick: 9)
        let current = Self.crawlerFrame(x: 14)
        XCTAssertEqual(EntityInterpolation.blend(previous: previous, current: current, alpha: .nan), current)
        XCTAssertEqual(EntityInterpolation.blend(previous: previous, current: current, alpha: 1.5), current)
        XCTAssertEqual(EntityInterpolation.blend(previous: previous, current: current, alpha: -0.5),
                       EntityInterpolation.blend(previous: previous, current: current, alpha: 0))
        XCTAssertTrue(Scene.render(current, previous: previous, alpha: -0.5).layers[4]
                      == Scene.render(Self.crawlerFrame(x: 10)).layers[4])
    }

    func testBlendKeepsEveryOtherField() {
        let frame = Scene.frame()
        XCTAssertEqual(EntityInterpolation.blend(previous: frame, current: frame, alpha: 0.5), frame)
        XCTAssertEqual(EntityInterpolation.blend(previous: Scene.frame(tick: 9), current: frame, alpha: 0.5), frame)

        let shifted = Scene.shifted(frame, dx: -3, dy: 2, tick: 9)
        let blended = EntityInterpolation.blend(previous: shifted, current: frame, alpha: 0.5)
        XCTAssertNotEqual(blended, frame)
        XCTAssertEqual(blended.creatures.map(\.position), [CellPosition(x: 7, y: 7), CellPosition(x: 27, y: 7)])
        XCTAssertEqual(blended.projectiles.map(\.position),
                       [FixedPoint(x: 18 * 256 - 384, y: 15 * 256 + 256)])
        XCTAssertEqual(blended.replacingEntities(creatures: frame.creatures, projectiles: frame.projectiles, witch: nil), frame)
        for (drawn, original) in zip(blended.creatures, frame.creatures) {
            XCTAssertEqual(drawn.moved(to: original.position), original)
        }
    }

    func testPureRepeatable() {
        let previous = Scene.shifted(Scene.frame(), dx: -3, dy: 2, tick: 9)
        let current = Scene.frame()
        XCTAssertEqual(EntityInterpolation.blend(previous: previous, current: current, alpha: 0.5),
                       EntityInterpolation.blend(previous: previous, current: current, alpha: 0.5))
        let first = Scene.render(current, previous: previous, alpha: 0.5)
        let second = Scene.render(current, previous: previous, alpha: 0.5)
        Self.assertSameImage(first, second, "repeat")
    }

    // MARK: - Camera pairing

    func testEntityInterpolationEdgeCases() {
        let target10 = SIMD2<Float>(20, 10)
        let target11 = SIMD2<Float>(24, 12)
        let target13 = SIMD2<Float>(30, 8)
        let target14 = SIMD2<Float>(32, 9)
        let frame10 = Self.crawlerFrame(x: 10, tick: 10, cameraTarget: target10)
        let frame11 = Self.crawlerFrame(x: 14, tick: 11, cameraTarget: target11)
        let frame13 = Self.crawlerFrame(x: 18, tick: 13, cameraTarget: target13)
        let frame14 = Self.crawlerFrame(x: 20, tick: 14, cameraTarget: target14)
        var controller = CameraController(seed: 1, tickInterval: 1)

        var pair = controller.entityInterpolation(for: frame10)
        XCTAssertNil(pair.previous, "fresh controller")
        XCTAssertEqual(pair.alpha, 1)

        _ = controller.advance(newFrame: frame10, displayTime: 9.5, deltaTime: 0, arrivalTime: 9)
        pair = controller.entityInterpolation(for: frame10)
        XCTAssertNil(pair.previous, "first frame")
        XCTAssertEqual(pair.alpha, 1)

        var camera = controller.advance(newFrame: frame11, displayTime: 10.5, deltaTime: 0, arrivalTime: 10)
        pair = controller.entityInterpolation(for: frame11)
        XCTAssertEqual(pair.previous, frame10)
        XCTAssertEqual(pair.alpha, 0.5)
        XCTAssertEqual(camera.position, target10 + (target11 - target10) * pair.alpha)
        let drawn = RenderGraph.defaultGraph.execute(
            frame: frame11, viewport: Scene.viewport, camera: Scene.camera,
            previousFrame: pair.previous, interpolationAlpha: pair.alpha)
        XCTAssertTrue(drawn[4].pixels
                      == Scene.render(Self.crawlerFrame(x: 12, tick: 11, cameraTarget: target11)).layers[4])

        pair = controller.entityInterpolation(for: frame10)
        XCTAssertNil(pair.previous, "late older frame")
        XCTAssertEqual(pair.alpha, 1)
        _ = controller.advance(newFrame: frame10, displayTime: 10.6, deltaTime: 0, arrivalTime: 9)
        pair = controller.entityInterpolation(for: frame11)
        XCTAssertEqual(pair.previous?.tick, 10, "a late older publish keeps the pair")

        camera = controller.advance(newFrame: frame13, displayTime: 11.25, deltaTime: 0, arrivalTime: 11)
        pair = controller.entityInterpolation(for: frame13)
        XCTAssertEqual(pair.previous?.tick, 11, "skipped tick pairs with the last drawn tick")
        XCTAssertEqual(pair.alpha, 0.25)
        XCTAssertEqual(camera.position, target11 + (target13 - target11) * pair.alpha)

        camera = controller.advance(newFrame: nil, displayTime: 12.5, deltaTime: 0)
        pair = controller.entityInterpolation(for: frame13)
        XCTAssertEqual(pair.alpha, 1, "past one interval")
        XCTAssertEqual(camera.position, target13)

        _ = controller.advance(newFrame: frame14, displayTime: 20.75, deltaTime: 0, arrivalTime: 20)
        camera = controller.advance(newFrame: nil, displayTime: 20.25, deltaTime: 0)
        pair = controller.entityInterpolation(for: frame14)
        XCTAssertEqual(pair.previous?.tick, 13)
        XCTAssertEqual(pair.alpha, 0.75, "display time regression holds the highest alpha")
        XCTAssertEqual(camera.position, target13 + (target14 - target13) * pair.alpha)
    }

    // MARK: - Filmstrip

    /// Renders the four cases at five alphas and checks each crop against its
    /// reference. With `NOIRPX_INTERPOLATION_FILMSTRIP` set to an absolute
    /// directory, also writes one PNG per case: the `.unlit` crops side by side.
    func testFilmstripCases() throws {
        struct FilmstripCase {
            let name: String
            let previous: RenderFrame
            let current: RenderFrame
            let reference: (Int) -> RenderFrame
            let cropTop: Int
        }
        let spawned = Scene.crawler(id: 30, at: CellPosition(x: 14, y: 3))
        let spawnCurrent = Scene.frame(creatures: [Scene.crawler(), Scene.basher, spawned])
        let removalCurrent = Scene.frame()
        let cases = [
            FilmstripCase(name: "creature", previous: Self.crawlerFrame(x: 10, tick: 9),
                          current: Self.crawlerFrame(x: 14), reference: { Self.crawlerFrame(x: 10 + $0) }, cropTop: 12),
            FilmstripCase(name: "projectile", previous: Self.projectileFrame(at: .fromCells(x: 10, y: 15), tick: 9),
                          current: Self.projectileFrame(at: .fromCells(x: 14, y: 15)),
                          reference: { Self.projectileFrame(at: .fromCells(x: 10 + $0, y: 15)) }, cropTop: 4),
            FilmstripCase(name: "spawn", previous: Scene.frame(tick: 9), current: spawnCurrent,
                          reference: { _ in spawnCurrent }, cropTop: 12),
            FilmstripCase(name: "removal",
                          previous: Scene.frame(tick: 9, creatures: [Scene.crawler(), Scene.basher, spawned.moved(to: CellPosition(x: 10, y: 3))]),
                          current: removalCurrent, reference: { _ in removalCurrent }, cropTop: 12)
        ]
        let cropLeft = Self.screenColumn(cellX: 4)
        let cropWidth = 24
        let cropHeight = 12
        let scale = 8
        let gap = 2

        var outputDirectory: String?
        if let directory = ProcessInfo.processInfo.environment["NOIRPX_INTERPOLATION_FILMSTRIP"] {
            if directory.hasPrefix("/") {
                try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
                outputDirectory = directory
            } else {
                XCTFail("NOIRPX_INTERPOLATION_FILMSTRIP must be an absolute path, got \(directory)")
            }
        }

        func crop(_ pixels: [UInt8], top: Int) -> [UInt8] {
            var out: [UInt8] = []
            for row in top..<(top + cropHeight) {
                let start = (row * Scene.viewport.columns + cropLeft) * 4
                out.append(contentsOf: pixels[start..<(start + cropWidth * 4)])
            }
            return out
        }

        for filmstripCase in cases {
            var crops: [[UInt8]] = []
            for (index, alpha) in Self.alphas.enumerated() {
                let drawn = crop(Scene.render(filmstripCase.current, previous: filmstripCase.previous, alpha: alpha).unlit,
                                 top: filmstripCase.cropTop)
                let reference = crop(Scene.render(filmstripCase.reference(index)).unlit, top: filmstripCase.cropTop)
                XCTAssertTrue(drawn == reference, "\(filmstripCase.name) at alpha \(alpha)")
                crops.append(drawn)
            }
            guard let directory = outputDirectory else { continue }

            let frameWidth = cropWidth * scale
            let width = crops.count * frameWidth + (crops.count - 1) * gap
            let height = cropHeight * scale
            var image = [UInt8](repeating: 0, count: width * height * 4)
            for pixel in 0..<(width * height) {
                image[pixel * 4] = 40
                image[pixel * 4 + 1] = 40
                image[pixel * 4 + 2] = 40
                image[pixel * 4 + 3] = 255
            }
            for (frameIndex, cropPixels) in crops.enumerated() {
                let left = frameIndex * (frameWidth + gap)
                for y in 0..<height {
                    for x in 0..<frameWidth {
                        let source = ((y / scale) * cropWidth + x / scale) * 4
                        let destination = (y * width + left + x) * 4
                        image[destination] = cropPixels[source]
                        image[destination + 1] = cropPixels[source + 1]
                        image[destination + 2] = cropPixels[source + 2]
                        image[destination + 3] = 255
                    }
                }
            }
            try PNGWriter.write(image, width: width, height: height,
                                to: (directory as NSString).appendingPathComponent("\(filmstripCase.name).png"))
        }
    }
}
