import MetalKit
import XCTest
@testable import GamePresentation
@testable import Noirpx
@testable import SimulationCore

/// The witch on the Metal path: frames drawn by the real renderer into an
/// offscreen target, read back and compared with `RenderGraph.image`.
///
/// `image` lights the world per cell while Metal samples the light map linearly,
/// so world pixels differ under a light gradient by design. Lit scenes therefore
/// compare only her own pixels; whatever hides her is compared under uniform light.
@MainActor
final class WitchMetalTests: MetalPictureTestCase {
    // MARK: - A1: her own pixels

    func testLitAndDarkWitchMatchesTheCPUImage() async throws {
        let light = RenderLightSource(
            id: 1, type: .point, position: CellPosition(x: player.x + 9, y: player.y + 7),
            color: SIMD3<Float>(1, 0.8, 0.5), radius: 7, castsOcclusion: true, intensity: 0.9,
            shadowSoftness: RenderLightSource.defaultShadowSoftness
        )
        for (name, lights) in [("lit", [ambient(0.15), light]), ("dark", [])] {
            for usesCPULightMap in [false, true] {
                let label = "\(name), \(usesCPULightMap ? "CPU" : "GPU") light map"
                let stage = try MetalPictureStage()
                try stage.enterScenario()
                stage.renderer.failingStepForTesting = usesCPULightMap ? .computeEncoder : nil
                let bundle = scene(on: stage, lights: lights, snapshot: floorSnapshot())
                let screen = try await stage.draw(bundle)
                let reference = try stage.reference(for: bundle)

                let pixels = reference.pixels { _, resolved in resolved.w > 0 }
                XCTAssertGreaterThanOrEqual(pixels.count, 200, label)
                let difference = largestDifference(at: pixels, screen, reference.image)
                print("witch, \(label): largest channel difference \(difference) over \(pixels.count) pixels")
                XCTAssertLessThanOrEqual(difference, Self.tolerance, label)

                let glow = reference.pixels { _, resolved in resolved.w == WitchRasterizer.glowAlpha }
                XCTAssertGreaterThanOrEqual(glow.count, 16, label)
                XCTAssertTrue(glow.allSatisfy { screen.brightness(at: $0) > 0 }, "\(label): the glow went dark")
                let cloth = reference.pixels { _, resolved in resolved.w == WitchRasterizer.litAlpha }
                let levels = Set(cloth.map { screen.brightness(at: $0) })
                XCTAssertEqual(levels == [0], lights.isEmpty, label)

                try await stage.assertErrors(usesCPULightMap ? ["CPU lighting fallback"] : [], label)
            }
        }
    }

    // MARK: - A3: what is drawn in front of her

    func testEverythingInFrontOfHerHidesHer() async throws {
        let stage = try MetalPictureStage()
        try stage.enterScenario()
        let position = FixedPoint.fromCells(x: playerCenter.x, y: playerCenter.y)
        let boss = try XCTUnwrap(RenderBoss(BossEncounter(
            arena: BossArena(originX: 0, originY: 0, mirrored: false), status: .engaged,
            health: BossEncounter.maxHealth, position: CellPosition(x: playerCenter.x - 16, y: playerCenter.y - 8),
            stage: .recover, stageTicksRemaining: 10, patternIndex: 0, target: nil, hitFlashTicksRemaining: 0,
            addIds: [], rewardPickupIds: []
        )))
        let tick = stage.tick + BlastFlash.maxLifetimeTicks
        let fronts: [(name: String, frame: RenderFrame)] = [
            ("boss", frame(tick: tick, lights: [ambient(1)], boss: boss)),
            ("pickup", frame(tick: tick, lights: [ambient(1)], pickups: [
                RenderPickup(PickupEntity(id: 1, drop: .gold(amount: 5), position: playerCenter)),
            ])),
            ("projectile", frame(tick: tick, lights: [ambient(1)], projectiles: [
                ProjectileSnapshot(id: 1, blueprintId: "firebolt", position: position, velocity: .zero,
                                   gravityFactor: 1, maxSpeed: 256, lifetimeTicks: 100, age: 0, hasImpacted: false),
            ])),
            ("particle", frame(tick: tick, lights: [ambient(1)], debris: [
                DebrisParticleSnapshot(from: DebrisParticle(id: 1, material: .sand, position: position,
                                                            velocity: .zero, gravityFactor: 128, lifetimeTicks: 120)),
            ])),
            ("flash", frame(tick: tick, lights: [ambient(1)], blastFlash: flash(tick: tick, around: playerCenter))),
            ("exit marker", frame(tick: tick, lights: [ambient(1)], exitBoundaryRow: playerCenter.y)),
        ]
        for front in fronts {
            let bundle = stage.bundle(snapshot: snapshot([:]), frame: front.frame, camera: camera)
            let screen = try await stage.draw(bundle)
            let reference = try stage.reference(for: bundle)
            let covered = reference.pixels { bare, resolved in bare.w > 0 && resolved != bare }
            XCTAssertGreaterThanOrEqual(covered.count, 16, front.name)
            XCTAssertLessThanOrEqual(largestDifference(at: covered, screen, reference.image), Self.tolerance,
                                     front.name)

            // The same picture without the front: she must not show through.
            let alone = try stage.reference(for: stage.bundle(
                snapshot: snapshot([:]), frame: frame(tick: tick, lights: [ambient(1)]), camera: camera))
            let changed = covered.filter { largestDifference(at: [$0], screen, alone.image) > 8 }
            XCTAssertGreaterThanOrEqual(changed.count, 16, "\(front.name) changed nothing")
        }
        try await stage.assertErrors([])
    }

    /// A creature covers her body and her free hat where it is painted; they show in its gaps.
    func testACreatureCoversHerPixelByPixel() async throws {
        let stage = try MetalPictureStage()
        try stage.enterScenario()
        let hat = CellPosition(x: player.x + 22, y: player.y + 4), tick = stage.tick + 1
        for (name, isHat, place) in [("body", false, playerCenter), ("free hat", true, hat)] {
            let witch = isHat ? witch(hatAt: hat) : nil
            let bundle = stage.bundle(snapshot: snapshot([:]), frame: frame(
                tick: tick, lights: [ambient(1)], witch: witch, creatures: [creature(.crawler, at: place)]),
                camera: camera)
            let screen = try await stage.draw(bundle)
            let reference = try stage.reference(for: bundle)
            let alone = try stage.reference(for: stage.bundle(
                snapshot: snapshot([:]), frame: frame(tick: tick, lights: [ambient(1)], witch: witch), camera: camera))
            let hers = reference.pixels(ofHat: isHat) { _, resolved in resolved.w > 0 }
            let figure = Set(reference.figurePixels())
            let covered = hers.filter { figure.contains($0) }, uncovered = hers.filter { !figure.contains($0) }
            XCTAssertGreaterThanOrEqual(covered.count, 16, name)
            XCTAssertGreaterThanOrEqual(uncovered.count, 16, name)
            XCTAssertLessThanOrEqual(largestDifference(at: hers, screen, reference.image), Self.tolerance, name)
            XCTAssertLessThanOrEqual(largestDifference(at: uncovered, screen, alone.image), Self.tolerance, name)
            let changed = covered.filter { largestDifference(at: [$0], screen, alone.image) > 8 }
            XCTAssertGreaterThanOrEqual(changed.count, 16, "\(name): the creature changed nothing")
        }
        try await stage.assertErrors([])
    }

    func testHUDIsDrawnOverHer() async throws {
        let stage = try MetalPictureStage()
        try stage.enterScenario()
        let first = scene(on: stage, lights: [ambient(1)])
        _ = try await stage.draw(first)
        let hud = try stage.reference(for: first).hud

        // Move the camera until her box lies under as much of the HUD as possible,
        // at least one cell inside the 64 x 40 cell picture.
        let scale = 10
        func coverage(_ camera: CellPosition) -> Int {
            let left = (player.x - camera.x + 32) * scale
            let bottom = (19 - player.y + camera.y + 1) * scale
            var count = 0
            for y in (bottom - FixtureCharacter.height * scale)..<bottom {
                for x in left..<(left + FixtureCharacter.width * scale)
                where hud.pixel(atX: x, y: y).w > 0 {
                    count += 1
                }
            }
            return count
        }
        var best = camera
        for y in (player.y + FixtureCharacter.height - 18)...(player.y + 18) {
            for x in (player.x + FixtureCharacter.width - 31)...(player.x + 31) {
                let candidate = CellPosition(x: x, y: y)
                if coverage(candidate) > coverage(best) { best = candidate }
            }
        }

        let bundle = scene(on: stage, lights: [ambient(1)], camera: best)
        let screen = try await stage.draw(bundle)
        let reference = try stage.reference(for: bundle)
        let covered = reference.pixels(underHUD: true) { _, resolved in resolved.w > 0 }
        XCTAssertGreaterThanOrEqual(covered.count, 16)
        assertHUDIsBlended(at: covered, screen, reference)
        try await stage.assertErrors([])
    }

    // MARK: - A4: translucent layers tint her

    func testFlashAndHalfAlphaParticleTintHer() async throws {
        let stage = try MetalPictureStage()
        try stage.enterScenario()
        let tick = stage.tick + BlastFlash.maxLifetimeTicks
        let lights = [ambient(0.3), RenderLightSource(
            id: 1, type: .point, position: CellPosition(x: player.x - 8, y: player.y + 6),
            color: SIMD3<Float>(0.6, 0.8, 1), radius: 8, castsOcclusion: false, intensity: 0.6,
            shadowSoftness: RenderLightSource.defaultShadowSoftness
        )]
        // The pass ages it by one tick before it fades it: one of the two ticks left, alpha 127.
        let emitter = RenderParticleEmitter(
            id: 1, type: .environmental, position: playerCenter,
            params: .init(color: SIMD3<Float>(0.2, 0.9, 0.3), particleCount: 1, size: 2), lifetime: 3, spawnTick: tick
        )
        let cases: [(name: String, frame: RenderFrame)] = [
            ("flash", frame(tick: tick, lights: lights, blastFlash: flash(tick: tick, around: playerCenter))),
            ("half-alpha particle", frame(tick: tick, lights: lights, emitters: [emitter])),
        ]
        for tint in cases {
            let bundle = stage.bundle(snapshot: snapshot([:]), frame: tint.frame, camera: camera)
            let screen = try await stage.draw(bundle)
            let reference = try stage.reference(for: bundle)
            let tinted = reference.pixels { bare, resolved in resolved.w > 0 && resolved != bare }
            XCTAssertGreaterThanOrEqual(tinted.count, 16, tint.name)
            XCTAssertLessThanOrEqual(largestDifference(at: tinted, screen, reference.image), Self.tolerance, tint.name)
            if !tint.frame.particleEmitters.isEmpty {
                let alphas = Set(tinted.map { reference.alpha(ofLayer: 3, at: $0) })
                XCTAssertTrue(alphas.allSatisfy { (1..<255).contains($0) }, "\(alphas) is not translucent")
            }
        }
        try await stage.assertErrors([])
    }

    // MARK: - A5: hazard marks

    func testHazardMarksShowOverHerInACaveAndAStreamedRun() async throws {
        for isStreamed in [false, true] {
            let label = isStreamed ? "streamed run" : "cave"
            let stage = try MetalPictureStage.texelPerPixel(isStreamed: isStreamed)
            try stage.startRun(seed: DailyWorld.seed)
            XCTAssertEqual(stage.base.residentChunks != nil, isStreamed, label)
            let player = stage.base.character.position
            let hazards: [CellPosition: Material] = [
                CellPosition(x: player.x + 1, y: player.y + 2): .fire,
                CellPosition(x: player.x + 2, y: player.y + 4): .pitch,
                CellPosition(x: player.x + 3, y: player.y + 5): .fire,
            ]
            let snapshot = snapshot(hazards, over: stage.base.snapshot)
            let center = stage.base.character.cameraCenter
            let frame = RenderFrame(
                creatures: [], particleEmitters: [], lightSources: [ambient(1)],
                camera: CameraData(targetCenter: SIMD2(Float(center.x), Float(center.y))), tick: stage.tick + 1,
                background: try XCTUnwrap(stage.base.renderFrame).background, playerPosition: player
            )
            let bundle = stage.bundle(snapshot: snapshot, frame: frame, camera: nil)
            let screen = try await stage.draw(bundle)
            let reference = try stage.reference(for: bundle)
            let viewport = reference.viewport
            let marks = PlayerOverlay.hazardMarks(
                in: snapshot, player: player, cameraX: viewport.center.x, cameraY: viewport.center.y,
                columns: viewport.columns, rows: viewport.rows)
            for hazard in hazards.keys {
                let index = (viewport.rows / 2 - 1 - hazard.y + viewport.center.y) * viewport.columns
                    + hazard.x - viewport.center.x + viewport.columns / 2
                XCTAssertTrue(marks.contains { $0.index == index }, "\(label): no mark at \(hazard)")
                let cell = reference.pixels(inCell: index)
                XCTAssertLessThanOrEqual(largestDifference(at: cell, screen, reference.image), Self.tolerance, label)
                XCTAssertTrue(cell.allSatisfy {
                    let color = screen.pixel(atX: $0.x, y: $0.y)
                    return Set([color.x, color.y, color.z]).isSubset(of: [0, 255])
                }, "\(label): the mark at \(hazard) is not black or white")
            }
            let hidden = reference.pixels { bare, resolved in bare.w > 0 && resolved.w == 0 }
            XCTAssertGreaterThanOrEqual(hidden.count, 16, "\(label): the marks lie beside her")

            let visible = reference.pixels { _, resolved in resolved.w > 0 }
            XCTAssertGreaterThanOrEqual(visible.count, 200, label)
            XCTAssertLessThanOrEqual(largestDifference(at: visible, screen, reference.image), Self.tolerance, label)
            try await stage.assertErrors([], label)
        }
    }

    // MARK: - A6: motion between ticks

    /// A run draws her between the last two ticks with the alpha the camera
    /// moves with, a quarter cell at a time, over a camera rounded to cells.
    func testSheMovesBetweenTicksInTheRoundedCamerasView() async throws {
        let stage = try MetalPictureStage.texelPerPixel()
        try stage.startRun(seed: DailyWorld.seed)
        stage.updatesModel = false
        let interval = FixedTickScheduler().interval
        var now = 100_000.0
        stage.renderer.frameClock = { now }

        let after = RenderWitch(WitchBody(at: player))
        var before = after
        let step: Int32 = 5 * 256
        before.joints = after.joints.map { FixedPoint(x: $0.x - step, y: $0.y) }
        let first = SIMD2<Float>(-33, -85), second = SIMD2<Float>(-30, -85)
        let tick = stage.tick
        let previous = stage.bundle(
            snapshot: snapshot([:]), frame: frame(tick: tick + 1, lights: [ambient(1)], witch: before, target: first),
            camera: nil)
        let current = stage.bundle(
            snapshot: snapshot([:]), frame: frame(tick: tick + 2, lights: [ambient(1)], witch: after, target: second),
            camera: nil)
        _ = try await stage.draw(previous, publishedAt: now)
        now += interval
        let arrival = now
        for alpha in [0, 0.25, 0.5, 0.75, 1] {
            now = arrival + alpha * interval
            let screen = try await stage.draw(current, publishedAt: arrival)
            let label = "alpha \(alpha)"
            XCTAssertEqual(try XCTUnwrap(stage.renderer.entityInterpolationForTesting).alpha, Float(alpha),
                           accuracy: 0.001, label)

            let reference = try stage.reference(for: current, previous: previous, alpha: Float(alpha))
            let viewport = reference.viewport
            XCTAssertEqual(viewport.scale, Double(WitchRasterizer.pixelsPerCell), "one texel a pixel")
            let cameraX = Int((first.x + (second.x - first.x) * Float(alpha)).rounded())
            XCTAssertEqual(viewport.center.x, cameraX, label)

            // Where the joints between the two ticks put the picture's outer columns.
            var rasterizer = WitchRasterizer()
            var picture = [UInt8](repeating: 0, count: WitchRasterizer.byteCount)
            let joints = after.joints.map { FixedPoint(x: $0.x - step + Int32(Double(step) * alpha), y: $0.y) }
            let origin = rasterizer.rasterize(joints: joints, facing: after.facing, isHatWorn: after.isHatWorn,
                                              isWandHeld: after.isWandHeld, into: &picture)
            let texels = (0..<WitchRasterizer.width * WitchRasterizer.height).filter { picture[$0 * 4 + 3] > 0 }
                .map { $0 % WitchRasterizer.width }
            let start = (origin.x - cameraX + viewport.columns / 2) * WitchRasterizer.pixelsPerCell
            let expected = start + (try XCTUnwrap(texels.min()))...start + (try XCTUnwrap(texels.max()))

            // The world is empty, so she is what differs from the plain background.
            let rows = (screen.height / 2 - 50)..<(screen.height / 2 + 50)
            let columns = (screen.width / 2 - 100)..<(screen.width / 2 + 100)
            let background = screen.pixel(atX: columns.lowerBound, y: rows.lowerBound)
            let seen = columns.filter { x in rows.contains { screen.pixel(atX: x, y: $0) != background } }
            XCTAssertEqual(seen.first, expected.lowerBound, label)
            XCTAssertEqual(seen.last, expected.upperBound, label)

            let pixels = reference.pixels { _, resolved in resolved.w > 0 }
            XCTAssertGreaterThanOrEqual(pixels.count, 200, label)
            XCTAssertLessThanOrEqual(largestDifference(at: pixels, screen, reference.image), Self.tolerance, label)
        }
        try await stage.assertErrors([])
    }

    // MARK: - A7: screens without a world

    /// The renderer has drawn her before, so a picture left bound would show.
    func testTitleAndLoadingScreensHoldNoWitch() async throws {
        let stage = try MetalPictureStage()
        try stage.enterScenario()
        _ = try await stage.draw(scene(on: stage, lights: [ambient(1)]))

        stage.model.handleActionTag(.sandboxToTitle)
        stage.model.simulationWorker.pump(steps: 0)
        XCTAssertFalse(stage.model.showsRunWorld)
        let title = try await stage.draw(nil)
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: title.width, destinationHeight: title.height))
        XCTAssertEqual(canvas.pixelScale, 1)
        var gameUI = GameUI.standard(canvas: canvas)
        let menu = DisplayListRaster.rasterize(gameUI.displayList(state: try XCTUnwrap(stage.model.displayState)))
        assertIdentical(title, Picture(menu, width: canvas.width), "title")

        stage.updatesModel = false
        stage.model.newRun(seed: DailyWorld.seed)
        let progress = try XCTUnwrap(stage.model.loadingProgress)
        let loading = try await stage.draw(nil)
        let expected = LoadingScreen.pixels(width: canvas.width, height: canvas.height, input: LoadingScreenInput(
            stage: try XCTUnwrap(LoadingScreenInput.Stage(rawValue: progress.stage.rawValue)),
            current: progress.current, total: progress.total, message: progress.message))
        assertIdentical(loading, Picture(expected, width: canvas.width), "loading")
        try await stage.assertErrors([])
    }

    // MARK: - A9: reuse

    func testSixtyFramesCreateNoResources() async throws {
        let stage = try MetalPictureStage()
        try stage.enterScenario()
        let start = stage.tick
        func draw(_ offset: UInt64) async throws {
            let frame = frame(tick: start + offset, lights: [ambient(1)])
            _ = try await stage.draw(stage.bundle(snapshot: snapshot([:]), frame: frame, camera: camera))
        }
        for offset in 1...6 { try await draw(UInt64(offset)) }
        let count = stage.renderer.lightingRing.resourceCreationCount
        XCTAssertGreaterThan(count, 0)
        for offset in 7...66 { try await draw(UInt64(offset)) }
        XCTAssertEqual(stage.renderer.lightingRing.resourceCreationCount, count)
        try await stage.assertErrors([])
    }

    // MARK: - The hat off her head

    func testLitAndDarkFreeHatMatchesTheCPUImage() async throws {
        let hat = CellPosition(x: player.x + 22, y: player.y + 1)
        let light = RenderLightSource(
            id: 1, type: .point, position: CellPosition(x: hat.x + 6, y: hat.y + 6),
            color: SIMD3<Float>(1, 0.8, 0.5), radius: 8, castsOcclusion: true, intensity: 0.9,
            shadowSoftness: RenderLightSource.defaultShadowSoftness
        )
        for (name, lights) in [("lit", [ambient(0.15), light]), ("dark", [])] {
            for usesCPULightMap in [false, true] {
                let label = "\(name), \(usesCPULightMap ? "CPU" : "GPU") light map"
                let stage = try MetalPictureStage()
                try stage.enterScenario()
                stage.renderer.failingStepForTesting = usesCPULightMap ? .computeEncoder : nil
                let bundle = stage.bundle(
                    snapshot: floorSnapshot(),
                    frame: frame(tick: stage.tick + 1, lights: lights, witch: witch(hatAt: hat)), camera: camera)
                let screen = try await stage.draw(bundle)
                let reference = try stage.reference(for: bundle)

                let pixels = reference.pixels(ofHat: true) { _, resolved in resolved.w > 0 }
                XCTAssertGreaterThanOrEqual(pixels.count, 200, label)
                let difference = largestDifference(at: pixels, screen, reference.image)
                print("hat, \(label): largest channel difference \(difference) over \(pixels.count) pixels")
                XCTAssertLessThanOrEqual(difference, Self.tolerance, label)
                XCTAssertEqual(Set(pixels.map { screen.brightness(at: $0) }) == [0], lights.isEmpty, label)

                let body = reference.pixels { _, resolved in resolved.w > 0 }
                XCTAssertGreaterThanOrEqual(body.count, 200, label)
                XCTAssertLessThanOrEqual(largestDifference(at: body, screen, reference.image), Self.tolerance, label)

                try await stage.assertErrors(usesCPULightMap ? ["CPU lighting fallback"] : [], label)
            }
        }
    }

    /// Whole, over her body, and cut off by each edge of the view.
    func testAFreeHatIsDrawnWhereverItLies() async throws {
        let stage = try MetalPictureStage()
        try stage.enterScenario()
        let places: [(name: String, hat: CellPosition)] = [
            ("beside her", CellPosition(x: camera.x + 10, y: camera.y)),
            ("over her", playerCenter),
            ("left edge", CellPosition(x: camera.x - 32, y: camera.y)),
            ("right edge", CellPosition(x: camera.x + 32, y: camera.y)),
            ("top edge", CellPosition(x: camera.x, y: camera.y + 19)),
            ("bottom edge", CellPosition(x: camera.x, y: camera.y - 20)),
        ]
        for (offset, place) in places.enumerated() {
            let frame = frame(tick: stage.tick + UInt64(offset) + 1, lights: [ambient(1)], witch: witch(hatAt: place.hat))
            let bundle = stage.bundle(snapshot: snapshot([:]), frame: frame, camera: camera)
            let screen = try await stage.draw(bundle)
            let reference = try stage.reference(for: bundle)
            let pixels = reference.pixels(ofHat: true) { _, resolved in resolved.w > 0 }
            XCTAssertGreaterThanOrEqual(pixels.count, 50, place.name)
            // Uniform light, so the world around it is comparable too.
            let around = reference.pixels(ofHat: true) { _, _ in true }
            XCTAssertLessThanOrEqual(largestDifference(at: around, screen, reference.image), Self.tolerance, place.name)
        }
        try await stage.assertErrors([])
    }

    func testWhatIsInFrontOfAFreeHatHidesIt() async throws {
        let stage = try MetalPictureStage()
        try stage.enterScenario()
        let hat = CellPosition(x: player.x + 22, y: player.y + 4), tick = stage.tick + 1
        let bundle = stage.bundle(snapshot: snapshot([:]), frame: frame(
            tick: tick, lights: [ambient(1)], witch: witch(hatAt: hat), debris: [
                DebrisParticleSnapshot(from: DebrisParticle(
                    id: 1, material: .sand, position: FixedPoint.fromCells(x: hat.x, y: hat.y), velocity: .zero,
                    gravityFactor: 128, lifetimeTicks: 120)),
            ]), camera: camera)
        let screen = try await stage.draw(bundle)
        let reference = try stage.reference(for: bundle)
        let covered = reference.pixels(ofHat: true) { bare, resolved in bare.w > 0 && resolved != bare }
        XCTAssertGreaterThanOrEqual(covered.count, 16)
        XCTAssertLessThanOrEqual(largestDifference(at: covered, screen, reference.image), Self.tolerance)
        try await stage.assertErrors([])
    }

    /// The hat's texture keeps the old picture, so it must not be drawn again.
    func testAReturnedHatLeavesNoPicture() async throws {
        let stage = try MetalPictureStage()
        try stage.enterScenario()
        let hat = CellPosition(x: player.x + 22, y: player.y + 4)
        var old: [Pixel] = []
        // Every slot of the ring once with the hat off, then once with it back.
        for offset in 1...6 {
            let isOff = offset <= 3
            let frame = frame(tick: stage.tick + UInt64(offset), lights: [ambient(1)],
                              witch: isOff ? witch(hatAt: hat) : nil)
            let bundle = stage.bundle(snapshot: snapshot([:]), frame: frame, camera: camera)
            let screen = try await stage.draw(bundle)
            let reference = try stage.reference(for: bundle)
            if isOff {
                old = reference.pixels(ofHat: true) { _, resolved in resolved.w > 0 }
                XCTAssertGreaterThanOrEqual(old.count, 200)
            }
            XCTAssertEqual(reference.resolved.isHatDrawn, isOff)
            XCTAssertLessThanOrEqual(largestDifference(at: old, screen, reference.image), Self.tolerance,
                                     "frame \(offset)")
        }
        try await stage.assertErrors([])
    }

    // MARK: - Scenes

    /// Her at her place, with her hat's base in the middle of `cell`.
    private func witch(hatAt cell: CellPosition) -> RenderWitch {
        let worn = RenderWitch(WitchBody(at: player))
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

    private func scene(on stage: MetalPictureStage, lights: [RenderLightSource], snapshot: SimulationSnapshot? = nil,
                       camera: CellPosition? = nil) -> SnapshotBundle {
        stage.bundle(snapshot: snapshot ?? self.snapshot([:]), frame: frame(tick: stage.tick + 1, lights: lights),
                     camera: camera ?? self.camera)
    }

    // MARK: - Comparison

    private func assertIdentical(_ screen: Picture, _ expected: Picture, _ name: String) {
        XCTAssertEqual(screen.width, expected.width, name)
        XCTAssertEqual(screen.height, expected.height, name)
        let pixels = (0..<screen.height).flatMap { y in (0..<screen.width).map { Pixel(x: $0, y: y) } }
        XCTAssertEqual(largestDifference(at: pixels, screen, expected), 0, name)
    }
}
