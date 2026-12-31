import MetalKit
import XCTest
@testable import GamePresentation
@testable import Noirpx
@testable import SimulationCore

/// The creatures on the Metal path: frames drawn by the real renderer into an
/// offscreen target, read back and compared with `RenderGraph.image` where a
/// figure is painted.
@MainActor
final class CreatureFigureMetalTests: MetalPictureTestCase {
    /// Away from the witch, near the middle of the scenario's view.
    private var place: CellPosition { CellPosition(x: camera.x + 8, y: camera.y) }

    // MARK: - Their own pixels

    /// Each kind plain, flashing, frozen and dying, side by side.
    func testEveryKindMatchesTheCPUImage() async throws {
        try await assertMatchesTheCPUImage(Creature.Kind.allCases) { kind, id, places in
            [creature(kind, id: id, at: places[0]),
             creature(kind, id: id + 1, at: places[1], hitFlashTicks: 3),
             creature(kind, id: id + 2, at: places[2], isFrozen: true),
             creature(kind, id: id + 3, at: places[3], animationState: .death)]
        }
    }

    /// Each kind that winds up on its first and its last tick, and on the last one
    /// also flashing and frozen.
    func testEveryWindUpMatchesTheCPUImage() async throws {
        let kinds = Creature.Kind.allCases.filter { species(for: $0).windUpTicks > 0 }
        XCTAssertFalse(kinds.isEmpty)
        try await assertMatchesTheCPUImage(kinds) { kind, id, places in
            [windingUp(kind, id: id, at: places[0], remaining: species(for: kind).windUpTicks),
             windingUp(kind, id: id + 1, at: places[1], remaining: 1),
             windingUp(kind, id: id + 2, at: places[2], remaining: 1, hitFlashTicks: 3),
             windingUp(kind, id: id + 3, at: places[3], remaining: 1, isFrozen: true)]
        }
    }

    /// A creature with `remaining` ticks of its wind-up to go.
    private func windingUp(_ kind: Creature.Kind, id: UInt64, at position: CellPosition, remaining: Int,
                           hitFlashTicks: UInt8 = 0, isFrozen: Bool = false) -> RenderCreature {
        var source = Creature(id: id, kind: kind, position: position)
        source.state = .windingUp
        source.windUpRemaining = remaining
        let creature = published(source, animationState: .attack, hitFlashTicks: hitFlashTicks, isFrozen: isFrozen)
        XCTAssertGreaterThan(creature.windUpProgress, 0, "\(kind)")
        return creature
    }

    /// Draws the four creatures that `creatures` makes of each kind, its first id and
    /// four places, lit and dark, with the light map of the GPU and of the CPU.
    private func assertMatchesTheCPUImage(
        _ kinds: [Creature.Kind], creatures: (Creature.Kind, UInt64, [CellPosition]) -> [RenderCreature]
    ) async throws {
        let light = RenderLightSource(
            id: 1, type: .point, position: CellPosition(x: camera.x, y: camera.y + 8),
            color: SIMD3<Float>(1, 0.8, 0.5), radius: 30, castsOcclusion: true, intensity: 0.9,
            shadowSoftness: RenderLightSource.defaultShadowSoftness
        )
        for (name, lights) in [("lit", [ambient(0.15), light]), ("dark", [])] {
            for usesCPULightMap in [false, true] {
                let mode = "\(name), \(usesCPULightMap ? "CPU" : "GPU") light map"
                let stage = try MetalPictureStage()
                try stage.enterScenario()
                stage.renderer.failingStepForTesting = usesCPULightMap ? .computeEncoder : nil
                var largest = 0, pixelCount = 0, glowCount = 0
                for (index, kind) in kinds.enumerated() {
                    let label = "\(kind), \(mode)", tick = stage.tick + UInt64(index) + 1
                    // Own ids for each kind, so that nothing blends from the frame before.
                    let id = UInt64(index) * 4 + 1
                    let places = [-22, -7, 8, 23].map { CellPosition(x: camera.x + $0, y: camera.y - 2) }
                    let bundle = stage.bundle(snapshot: floorSnapshot(), frame: frame(
                        tick: tick, lights: lights, creatures: creatures(kind, id, places)), camera: camera)
                    let screen = try await stage.draw(bundle)
                    let reference = try stage.reference(for: bundle)

                    let pixels = reference.figurePixels()
                    XCTAssertGreaterThanOrEqual(pixels.count, 500, label)
                    let difference = largestDifference(at: pixels, screen, reference.image)
                    XCTAssertLessThanOrEqual(difference, Self.tolerance, label)
                    largest = max(largest, difference)
                    pixelCount += pixels.count

                    let glow = reference.figurePixels { bare, _ in bare == FigureCanvas.glowAlpha }
                    glowCount += glow.count
                    XCTAssertTrue(glow.allSatisfy { screen.brightness(at: $0) > 0 }, "\(label): the glow went dark")
                    let body = reference.figurePixels { bare, _ in bare == FigureCanvas.litAlpha }
                    XCTAssertEqual(Set(body.map { screen.brightness(at: $0) }) == [0], lights.isEmpty, label)
                }
                print("figures, \(mode): largest channel difference \(largest) over \(pixelCount) pixels")
                XCTAssertGreaterThanOrEqual(glowCount, 500, mode)
                try await stage.assertErrors(usesCPULightMap ? ["CPU lighting fallback"] : [], mode)
            }
        }
    }

    /// A worm across several windows under a light that falls off along it.
    func testALongWormHasNoSeams() async throws {
        let stage = try MetalPictureStage()
        try stage.enterScenario()
        var source = Creature(id: 1, kind: .largeWorm, position: CellPosition(x: camera.x + 24, y: camera.y - 4))
        let count = try XCTUnwrap(source.segmentedBody).segments.count
        let bend = count * 2 / 3
        source.segmentedBody = Creature.SegmentedBody(segments: (0..<count).map { index in
            Creature.WormSegment(position: CellPosition(x: source.position.x - min(index, bend) * 2,
                                                        y: source.position.y + max(index - bend, 0) * 2))
        })
        let light = RenderLightSource(
            id: 1, type: .point, position: CellPosition(x: camera.x + 20, y: camera.y + 4),
            color: SIMD3<Float>(0.6, 0.8, 1), radius: 40, castsOcclusion: false, intensity: 0.9,
            shadowSoftness: RenderLightSource.defaultShadowSoftness)
        let bundle = stage.bundle(snapshot: snapshot([:]), frame: frame(
            tick: stage.tick + 1, lights: [ambient(0.2), light], creatures: [published(source)]), camera: camera)
        let screen = try await stage.draw(bundle)
        let reference = try stage.reference(for: bundle)
        XCTAssertGreaterThan(reference.resolvedFigures.windows.count, 2)
        let pixels = reference.figurePixels()
        XCTAssertGreaterThanOrEqual(pixels.count, 1000)
        XCTAssertLessThanOrEqual(largestDifference(at: pixels, screen, reference.image), Self.tolerance)
        try await stage.assertErrors([])
    }

    func testACreatureCutOffByAnEdgeOfTheView() async throws {
        let stage = try MetalPictureStage()
        try stage.enterScenario()
        let places: [(name: String, position: CellPosition)] = [
            ("left edge", CellPosition(x: camera.x - 32, y: camera.y)),
            ("right edge", CellPosition(x: camera.x + 31, y: camera.y)),
            ("top edge", CellPosition(x: camera.x + 8, y: camera.y + 19)),
            ("bottom edge", CellPosition(x: camera.x + 8, y: camera.y - 20)),
        ]
        for (index, place) in places.enumerated() {
            let bundle = stage.bundle(snapshot: snapshot([:]), frame: frame(
                tick: stage.tick + UInt64(index) + 1, lights: [ambient(1)],
                creatures: [creature(.crawler, id: UInt64(index) + 1, at: place.position)]), camera: camera)
            let screen = try await stage.draw(bundle)
            let reference = try stage.reference(for: bundle)
            let pixels = reference.figurePixels()
            XCTAssertGreaterThanOrEqual(pixels.count, 50, place.name)
            XCTAssertLessThanOrEqual(largestDifference(at: pixels, screen, reference.image), Self.tolerance, place.name)
        }
        try await stage.assertErrors([])
    }

    // MARK: - Motion between ticks

    /// A run draws a walker and a worm between the last two ticks.
    func testTheyMoveBetweenTicks() async throws {
        let stage = try MetalPictureStage.texelPerPixel()
        try stage.startRun(seed: DailyWorld.seed)
        stage.updatesModel = false
        let interval = FixedTickScheduler().interval
        var now = 100_000.0
        stage.renderer.frameClock = { now }

        let tick = stage.tick
        func bundle(_ offset: UInt64, step: Int) -> SnapshotBundle {
            stage.bundle(snapshot: snapshot([:]), frame: frame(tick: tick + offset, lights: [ambient(1)], creatures: [
                creature(.crawler, id: 1, at: CellPosition(x: place.x + step, y: place.y)),
                creature(.largeWorm, id: 2, at: CellPosition(x: place.x + step, y: place.y + 20)),
            ]), camera: nil)
        }
        let previous = bundle(1, step: 0), current = bundle(2, step: 3)
        _ = try await stage.draw(previous, publishedAt: now)
        now += interval * 1.5
        let screen = try await stage.draw(current, publishedAt: now - interval / 2)
        XCTAssertEqual(try XCTUnwrap(stage.renderer.entityInterpolationForTesting).alpha, 0.5, accuracy: 0.001)

        let reference = try stage.reference(for: current, previous: previous, alpha: 0.5)
        let pixels = reference.figurePixels()
        XCTAssertGreaterThanOrEqual(pixels.count, 400)
        XCTAssertLessThanOrEqual(largestDifference(at: pixels, screen, reference.image), Self.tolerance)
        let arrived = try stage.reference(for: current)
        XCTAssertNotEqual(Set(arrived.figurePixels()), Set(pixels), "they were drawn where the tick ends")
        try await stage.assertErrors([])
    }

    // MARK: - Draw order

    func testWhatIsInFrontCoversThemAndWhatIsBehindDoesNot() async throws {
        let stage = try MetalPictureStage()
        try stage.enterScenario()
        let tick = stage.tick + BlastFlash.maxLifetimeTicks
        let body = [creature(.crawler, at: place)]
        let boss = try XCTUnwrap(RenderBoss(BossEncounter(
            arena: BossArena(originX: 0, originY: 0, mirrored: false), status: .engaged,
            health: BossEncounter.maxHealth, position: CellPosition(x: place.x - 16, y: place.y - 8),
            stage: .recover, stageTicksRemaining: 10, patternIndex: 0, target: nil, hitFlashTicksRemaining: 0,
            addIds: [], rewardPickupIds: []
        )))
        let around = (-2...2).flatMap { dy in (-2...2).map { dx in
            FixedPoint.fromCells(x: place.x + dx, y: place.y + dy)
        } }
        enum Effect { case hides, tints, isBehind }
        let cases: [(name: String, effect: Effect, layer: Int?, frame: RenderFrame)] = [
            ("boss", .hides, nil, frame(tick: tick, lights: [ambient(1)], creatures: body, boss: boss)),
            ("pickup", .hides, nil, frame(tick: tick, lights: [ambient(1)], creatures: body, pickups: [
                RenderPickup(PickupEntity(id: 1, drop: .gold(amount: 5), position: place)),
            ])),
            ("exit marker", .hides, nil, frame(tick: tick, lights: [ambient(1)], creatures: body,
                                               exitBoundaryRow: place.y)),
            ("flash", .tints, nil, frame(tick: tick, lights: [ambient(1)], creatures: body,
                                         blastFlash: flash(tick: tick, around: place))),
            ("projectile", .isBehind, 2, frame(tick: tick, lights: [ambient(1)], creatures: body,
                                               projectiles: around.enumerated().map { index, position in
                ProjectileSnapshot(id: UInt64(index) + 1, blueprintId: "firebolt", position: position, velocity: .zero,
                                   gravityFactor: 1, maxSpeed: 256, lifetimeTicks: 100, age: 0, hasImpacted: false)
            })),
            ("particle", .isBehind, 3, frame(tick: tick, lights: [ambient(1)], creatures: body,
                                             debris: around.enumerated().map { index, position in
                DebrisParticleSnapshot(from: DebrisParticle(id: UInt64(index) + 1, material: .sand, position: position,
                                                            velocity: .zero, gravityFactor: 128, lifetimeTicks: 120))
            })),
        ]
        let uncovered = stage.bundle(snapshot: snapshot([:]), frame: frame(
            tick: tick, lights: [ambient(1)], creatures: body), camera: camera)
        _ = try await stage.draw(uncovered)
        let alone = try stage.reference(for: uncovered)
        for front in cases {
            let bundle = stage.bundle(snapshot: snapshot([:]), frame: front.frame, camera: camera)
            let screen = try await stage.draw(bundle)
            let reference = try stage.reference(for: bundle)
            let pixels = reference.figurePixels()
            XCTAssertLessThanOrEqual(largestDifference(at: pixels, screen, reference.image), Self.tolerance, front.name)

            let hidden = reference.figurePixels { _, resolved in resolved == 0 }
            let changed = pixels.filter { largestDifference(at: [$0], screen, alone.image) > 8 }
            switch front.effect {
            case .hides:
                XCTAssertGreaterThanOrEqual(hidden.count, 16, front.name)
                XCTAssertGreaterThanOrEqual(changed.count, 16, "\(front.name) changed nothing")
            case .tints:
                XCTAssertEqual(hidden.count, 0, front.name)
                XCTAssertGreaterThanOrEqual(changed.count, 16, "\(front.name) changed nothing")
            case .isBehind:
                XCTAssertEqual(hidden.count, 0, front.name)
                XCTAssertEqual(changed.count, 0, "\(front.name) cut the figure")
                let layer = try XCTUnwrap(front.layer)
                let behind = pixels.filter { reference.alpha(ofLayer: layer, at: $0) > 0 }
                XCTAssertGreaterThanOrEqual(behind.count, 16, "\(front.name) lies beside the figure")
            }
        }
        try await stage.assertErrors([])
    }

    func testTheLaterCreatureIsInFront() async throws {
        let stage = try MetalPictureStage()
        try stage.enterScenario()
        let tick = stage.tick + 1
        let early = creature(.basher, id: 1, at: place)
        let late = creature(.crawler, id: 2, at: CellPosition(x: place.x + 2, y: place.y))
        func bundle(_ creatures: [RenderCreature]) -> SnapshotBundle {
            stage.bundle(snapshot: snapshot([:]), frame: frame(tick: tick, lights: [ambient(1)], creatures: creatures),
                         camera: camera)
        }
        let both = bundle([early, late])
        let screen = try await stage.draw(both)
        let reference = try stage.reference(for: both)
        XCTAssertLessThanOrEqual(largestDifference(at: reference.figurePixels(), screen, reference.image), Self.tolerance)

        let lateAlone = try stage.reference(for: bundle([late])), earlyAlone = try stage.reference(for: bundle([early]))
        let covered = Set(earlyAlone.figurePixels())
        let overlap = lateAlone.figurePixels().filter { covered.contains($0) }
        XCTAssertLessThanOrEqual(largestDifference(at: overlap, screen, lateAlone.image), Self.tolerance)
        let differing = overlap.filter { largestDifference(at: [$0], earlyAlone.image, lateAlone.image) > 8 }
        XCTAssertGreaterThanOrEqual(differing.count, 16)
        try await stage.assertErrors([])
    }

    func testHUDIsDrawnOverThem() async throws {
        let stage = try MetalPictureStage()
        try stage.enterScenario()
        let first = stage.bundle(snapshot: snapshot([:]), frame: frame(tick: stage.tick + 1, lights: [ambient(1)]),
                                 camera: camera)
        _ = try await stage.draw(first)
        let empty = try stage.reference(for: first)

        // The place whose surroundings lie under as much of the HUD as possible.
        let columns = empty.viewport.columns, rows = empty.viewport.rows
        let isCovered = (0..<columns * rows).map { index in
            empty.pixels(inCell: index).contains { empty.hud.pixel(atX: $0.x, y: $0.y).w > 0 }
        }
        var best = (count: 0, column: 0, row: 0)
        for row in 3..<(rows - 3) {
            for column in 3..<(columns - 3) {
                let count = (-3...3).reduce(0) { sum, dy in
                    sum + (-3...3).filter { isCovered[(row + dy) * columns + column + $0] }.count
                }
                if count > best.count { best = (count, column, row) }
            }
        }
        let under = CellPosition(x: camera.x - columns / 2 + best.column, y: camera.y + rows / 2 - 1 - best.row)

        let bundle = stage.bundle(snapshot: snapshot([:]), frame: frame(
            tick: stage.tick + 2, lights: [ambient(1)], creatures: [creature(.crawler, at: under)]), camera: camera)
        let screen = try await stage.draw(bundle)
        let reference = try stage.reference(for: bundle)
        let covered = reference.figurePixels(underHUD: true)
        XCTAssertGreaterThanOrEqual(covered.count, 16)
        assertHUDIsBlended(at: covered, screen, reference)
        try await stage.assertErrors([])
    }

    // MARK: - The atlas

    func testAtlasHeightFollowsTheWindowCount() {
        let expected = [0: 1024, 1: 1024, 256: 1024, 257: 2048, 512: 2048, 513: 4096,
                        CreatureFigureLayer.maximumWindowCount: 4096]
        for (count, height) in expected {
            XCTAssertEqual(MetalRenderer.figureAtlasHeight(windowCount: count), height, "\(count) windows")
        }
    }

    /// 60 frames with one creature, then counts that fall and rise again.
    func testSteadyAndChangingCountsCreateNoResources() async throws {
        let stage = try MetalPictureStage()
        try stage.enterScenario()
        var tick = stage.tick
        func draw(_ count: Int) async throws -> (bundle: SnapshotBundle, screen: Picture) {
            tick += 1
            let bundle = stage.bundle(snapshot: snapshot([:]), frame: frame(
                tick: tick, lights: [ambient(1)], creatures: crowd(count)), camera: camera)
            return (bundle, try await stage.draw(bundle))
        }
        let ring = stage.renderer.lightingRing
        for _ in 1...6 { _ = try await draw(1) }
        let small = ring.resourceCreationCount
        XCTAssertGreaterThan(small, 0)
        for _ in 7...66 { _ = try await draw(1) }
        XCTAssertEqual(ring.resourceCreationCount, small)

        for _ in 1...3 { _ = try await draw(300) }
        let large = ring.resourceCreationCount
        XCTAssertEqual(large, small + 3 * 2, "every slot of the ring takes a larger atlas and a larger buffer once")
        for count in [0, 300, 10, 0, 1, 300, 10, 10, 300] {
            let (bundle, screen) = try await draw(count)
            XCTAssertEqual(ring.resourceCreationCount, large, "\(count) creatures")
            let reference = try stage.reference(for: bundle)
            if count == 300 { XCTAssertGreaterThan(reference.resolvedFigures.windows.count, 256) }
            let pixels = reference.figurePixels()
            XCTAssertEqual(pixels.isEmpty, count == 0)
            XCTAssertLessThanOrEqual(largestDifference(at: pixels, screen, reference.image), Self.tolerance,
                                     "\(count) creatures")
        }
        try await stage.assertErrors([])
    }

    func testPicturesThatDoNotFitAreReportedOnce() async throws {
        let stage = try MetalPictureStage()
        try stage.enterScenario()
        for offset in 1...2 {
            let bundle = stage.bundle(snapshot: snapshot([:]), frame: frame(
                tick: stage.tick + UInt64(offset), lights: [ambient(1)],
                creatures: crowd(CreatureFigureLayer.maximumWindowCount + 50)), camera: camera)
            let screen = try await stage.draw(bundle)
            let reference = try stage.reference(for: bundle)
            XCTAssertEqual(reference.resolvedFigures.windows.count, CreatureFigureLayer.maximumWindowCount)
            XCTAssertGreaterThan(reference.resolvedFigures.droppedCount, 0)
            XCTAssertLessThanOrEqual(largestDifference(at: reference.figurePixels(), screen, reference.image),
                                     Self.tolerance)
        }
        try await stage.assertErrors(["creature pictures do not fit into the figure atlas"])
    }

    // MARK: - Scenes

    /// `count` crawlers all over the scenario's view, in the same places every time.
    private func crowd(_ count: Int) -> [RenderCreature] {
        (0..<count).map { index in
            creature(.crawler, id: UInt64(index) + 1,
                     at: CellPosition(x: camera.x - 26 + index * 7 % 53, y: camera.y - 14 + index * 5 % 29))
        }
    }
}
