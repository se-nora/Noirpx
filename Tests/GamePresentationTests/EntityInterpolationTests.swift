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

    private static func assertSameImage(
        _ drawn: Scene.Drawing,
        _ reference: Scene.Drawing,
        _ message: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for index in 0..<7 {
            XCTAssertTrue(drawn.layers[index] == reference.layers[index], "\(message): layer \(index)", file: file, line: line)
        }
        XCTAssertTrue(drawn.unlit == reference.unlit, "\(message): unlit composite", file: file, line: line)
        XCTAssertTrue(drawn.lit == reference.lit, "\(message): lit composite", file: file, line: line)
        XCTAssertTrue(drawn.image == reference.image, "\(message): whole picture", file: file, line: line)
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
            XCTAssertTrue(drawn.image == reference.image, "alpha \(alpha)")
        }
        XCTAssertFalse(Scene.render(Self.crawlerFrame(x: 12)).image == Scene.render(current).image,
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

    func testHitFlashFollowsInterpolatedFigure() {
        let flash = UInt8(Creature.hitFlashDurationTicks)
        let previous = Self.crawlerFrame(x: 10, tick: 9, hitFlashTicks: flash)
        let current = Self.crawlerFrame(x: 14, hitFlashTicks: flash)
        let drawn = Scene.render(current, previous: previous, alpha: 0.5).image
        XCTAssertTrue(drawn == Scene.render(Self.crawlerFrame(x: 12, hitFlashTicks: flash)).image)
        XCTAssertFalse(drawn == Scene.render(Self.crawlerFrame(x: 12)).image, "the flash must show")
    }

    func testCurrentAnimationStateKept() {
        let previous = Scene.frame(tick: 9, creatures: [
            Scene.crawler(at: CellPosition(x: 10, y: 6), animationState: .walk), Scene.basher
        ])
        let currentCrawler = Scene.crawler(
            at: CellPosition(x: 14, y: 6), velocity: SIMD2<Int32>(4, 0), animationState: .attack, hitFlashTicks: 2)
        let current = Scene.frame(creatures: [currentCrawler, Scene.basher])

        var creature = current.drawnCreatures(previous: previous, alpha: 0.5)[0]
        XCTAssertNotEqual(creature.joints, currentCrawler.joints)
        creature.joints = currentCrawler.joints
        XCTAssertEqual(creature, currentCrawler, "only the joints are blended")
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
        for sign in [1, -1] {
            for (delta, expected) in [(4, 2), (32, 16)] {
                XCTAssertEqual(
                    EntityInterpolation.blendedPoint(
                        from: FixedPoint(x: 0, y: 0), to: FixedPoint(x: Int32(sign * delta * 256), y: 0), alpha: 0.5),
                    FixedPoint(x: Int32(sign * expected * 256), y: 0))
                XCTAssertEqual(
                    EntityInterpolation.blendedPoint(
                        from: FixedPoint(x: 0, y: 0), to: FixedPoint(x: 0, y: Int32(sign * delta * 256)), alpha: 0.5),
                    FixedPoint(x: 0, y: Int32(sign * expected * 256)))
            }
            for raw in [sign * (32 * 256 + 1), sign * 33 * 256] {
                XCTAssertNil(EntityInterpolation.blendedPoint(
                    from: FixedPoint(x: 0, y: 0), to: FixedPoint(x: Int32(raw), y: 0), alpha: 0.5))
                XCTAssertNil(EntityInterpolation.blendedPoint(
                    from: FixedPoint(x: 0, y: 0), to: FixedPoint(x: 0, y: Int32(raw)), alpha: 0.5))
            }
        }

        // Through the frame: a 33-cell jump draws at the current tick, a 32-cell one glides.
        let current = Scene.frame(projectiles: [Scene.projectile(at: .fromCells(x: 14, y: 15))])
        let teleported = Scene.frame(
            tick: 9,
            projectiles: [Scene.projectile(at: .fromCells(x: 14, y: 15 + 33))])
        XCTAssertEqual(EntityInterpolation.blend(previous: teleported, current: current, alpha: 0.5), current)
        let glided = Scene.frame(
            tick: 9,
            projectiles: [Scene.projectile(at: .fromCells(x: 14, y: 15 + 32))])
        let blended = EntityInterpolation.blend(previous: glided, current: current, alpha: 0.5)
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
        XCTAssertEqual(current.drawnCreatures(previous: kindMismatch, alpha: 0.5), current.creatures,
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
        XCTAssertEqual(current.drawnCreatures(previous: previousLevel, alpha: 0.5), current.creatures,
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
        XCTAssertEqual(EntityInterpolation.offset(delta: -4, alpha: 0.25), -1)
        XCTAssertEqual(EntityInterpolation.offset(delta: -10, alpha: 0.25), -3)
    }

    func testAlphaClamp() {
        XCTAssertEqual(EntityInterpolation.clampedAlpha(.nan), 1)
        XCTAssertEqual(EntityInterpolation.clampedAlpha(-0.5), 0)
        XCTAssertEqual(EntityInterpolation.clampedAlpha(1.5), 1)
        XCTAssertEqual(EntityInterpolation.clampedAlpha(0.25), 0.25)

        let previous = Self.projectileFrame(at: .fromCells(x: 10, y: 15), tick: 9)
        let current = Self.projectileFrame(at: .fromCells(x: 14, y: 15))
        XCTAssertEqual(EntityInterpolation.blend(previous: previous, current: current, alpha: .nan), current)
        XCTAssertEqual(EntityInterpolation.blend(previous: previous, current: current, alpha: 1.5), current)
        XCTAssertEqual(EntityInterpolation.blend(previous: previous, current: current, alpha: -0.5),
                       EntityInterpolation.blend(previous: previous, current: current, alpha: 0))
        XCTAssertTrue(Scene.render(Self.crawlerFrame(x: 14), previous: Self.crawlerFrame(x: 10, tick: 9), alpha: -0.5).image
                      == Scene.render(Self.crawlerFrame(x: 10)).image)
    }

    func testBlendKeepsEveryOtherField() {
        let frame = Scene.frame()
        XCTAssertEqual(EntityInterpolation.blend(previous: frame, current: frame, alpha: 0.5), frame)
        XCTAssertEqual(EntityInterpolation.blend(previous: Scene.frame(tick: 9), current: frame, alpha: 0.5), frame)

        let shifted = Scene.shifted(frame, dx: -3, dy: 2, tick: 9)
        let blended = EntityInterpolation.blend(previous: shifted, current: frame, alpha: 0.5)
        XCTAssertNotEqual(blended, frame)
        XCTAssertEqual(blended.projectiles.map(\.position),
                       [FixedPoint(x: 18 * 256 - 384, y: 15 * 256 + 256)])
        XCTAssertEqual(blended.replacingEntities(projectiles: frame.projectiles, witch: nil), frame)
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
        XCTAssertTrue(Scene.render(frame11, previous: pair.previous, alpha: pair.alpha).image
                      == Scene.render(Self.crawlerFrame(x: 12, tick: 11, cameraTarget: target11)).image)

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
    /// directory, also writes one PNG per case: the crops side by side.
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
                          previous: Scene.frame(tick: 9, creatures: [Scene.crawler(), Scene.basher, Scene.crawler(id: 30, at: CellPosition(x: 10, y: 3))]),
                          current: removalCurrent, reference: { _ in removalCurrent }, cropTop: 12)
        ]
        let cropLeft = Self.screenColumn(cellX: 4)
        let pixelsPerCell = FigureCanvas.pixelsPerCell
        let cropWidth = 24 * pixelsPerCell
        let cropHeight = 12 * pixelsPerCell
        let scale = 2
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
            for row in (top * pixelsPerCell)..<(top * pixelsPerCell + cropHeight) {
                let start = (row * Scene.viewport.columns + cropLeft) * pixelsPerCell * 4
                out.append(contentsOf: pixels[start..<(start + cropWidth * 4)])
            }
            return out
        }

        for filmstripCase in cases {
            var crops: [[UInt8]] = []
            for (index, alpha) in Self.alphas.enumerated() {
                let drawn = crop(Scene.render(filmstripCase.current, previous: filmstripCase.previous, alpha: alpha).image,
                                 top: filmstripCase.cropTop)
                let reference = crop(Scene.render(filmstripCase.reference(index)).image, top: filmstripCase.cropTop)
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
