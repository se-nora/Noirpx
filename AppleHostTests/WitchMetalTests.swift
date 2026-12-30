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
final class WitchMetalTests: XCTestCase {
    /// Largest accepted per-channel difference between Metal and the CPU.
    private static let tolerance = 2

    private let player = CellPosition(x: -37, y: -90)
    private let camera = CellPosition(x: -30, y: -85)
    private var playerCenter: CellPosition { CellPosition(x: player.x + 2, y: player.y + 4) }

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
                let stage = try WitchStage()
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
        let stage = try WitchStage()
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
            ("creature", frame(tick: tick, lights: [ambient(1)], creatures: [
                crawler(at: playerCenter),
            ])),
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
            ("flash", frame(tick: tick, lights: [ambient(1)], blastFlash: flash(tick: tick))),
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

    func testHUDIsDrawnOverHer() async throws {
        let stage = try WitchStage()
        try stage.enterScenario()
        let first = scene(on: stage, lights: [ambient(1)])
        _ = try await stage.draw(first)
        let hud = try stage.reference(for: first).hud

        // Move the camera until her box lies under as much of the HUD as possible.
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
        for y in (player.y - 9)...(player.y + 18) {
            for x in (player.x - 26)...(player.x + 31) {
                let candidate = CellPosition(x: x, y: y)
                if coverage(candidate) > coverage(best) { best = candidate }
            }
        }

        let bundle = scene(on: stage, lights: [ambient(1)], camera: best)
        let screen = try await stage.draw(bundle)
        let reference = try stage.reference(for: bundle)
        let covered = reference.pixels(underHUD: true) { _, resolved in resolved.w > 0 }
        XCTAssertGreaterThanOrEqual(covered.count, 16)
        for pixel in covered {
            let top = reference.hud.pixel(atX: pixel.x, y: pixel.y)
            let below = reference.image.pixel(atX: pixel.x, y: pixel.y)
            let seen = screen.pixel(atX: pixel.x, y: pixel.y)
            for channel in 0..<3 {
                let expected = (Int(top[channel]) * Int(top.w) + Int(below[channel]) * (255 - Int(top.w))) / 255
                XCTAssertLessThanOrEqual(abs(Int(seen[channel]) - expected), Self.tolerance, "\(pixel)")
            }
        }
        try await stage.assertErrors([])
    }

    // MARK: - A4: translucent layers tint her

    func testFlashAndHalfAlphaParticleTintHer() async throws {
        let stage = try WitchStage()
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
            ("flash", frame(tick: tick, lights: lights, blastFlash: flash(tick: tick))),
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
                let alphas = Set(tinted.map { reference.particleAlpha(at: $0) })
                XCTAssertTrue(alphas.allSatisfy { (1..<255).contains($0) }, "\(alphas) is not translucent")
            }
        }
        try await stage.assertErrors([])
    }

    // MARK: - A5: hazard marks

    func testHazardMarksShowOverHerInACaveAndAStreamedRun() async throws {
        for isStreamed in [false, true] {
            let label = isStreamed ? "streamed run" : "cave"
            let stage = try WitchStage.texelPerPixel(isStreamed: isStreamed)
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
        let stage = try WitchStage.texelPerPixel()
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
        let stage = try WitchStage()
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
        let stage = try WitchStage()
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
                let stage = try WitchStage()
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
        let stage = try WitchStage()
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
        let stage = try WitchStage()
        try stage.enterScenario()
        let hat = CellPosition(x: player.x + 22, y: player.y + 4), tick = stage.tick + 1
        let witch = witch(hatAt: hat)
        let fronts: [(name: String, frame: RenderFrame)] = [
            ("creature", frame(tick: tick, lights: [ambient(1)], witch: witch, creatures: [
                crawler(at: hat),
            ])),
            ("particle", frame(tick: tick, lights: [ambient(1)], witch: witch, debris: [
                DebrisParticleSnapshot(from: DebrisParticle(
                    id: 1, material: .sand, position: FixedPoint.fromCells(x: hat.x, y: hat.y), velocity: .zero,
                    gravityFactor: 128, lifetimeTicks: 120)),
            ])),
        ]
        for front in fronts {
            let bundle = stage.bundle(snapshot: snapshot([:]), frame: front.frame, camera: camera)
            let screen = try await stage.draw(bundle)
            let reference = try stage.reference(for: bundle)
            let covered = reference.pixels(ofHat: true) { bare, resolved in bare.w > 0 && resolved != bare }
            XCTAssertGreaterThanOrEqual(covered.count, 16, front.name)
            XCTAssertLessThanOrEqual(largestDifference(at: covered, screen, reference.image), Self.tolerance,
                                     front.name)
        }
        try await stage.assertErrors([])
    }

    /// The hat's texture keeps the old picture, so it must not be drawn again.
    func testAReturnedHatLeavesNoPicture() async throws {
        let stage = try WitchStage()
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

    /// A crawler that stands still, facing right.
    private func crawler(at position: CellPosition) -> RenderCreature {
        let anatomy = CreatureAnatomy.anatomy(for: .crawler)
        var joints = [FixedPoint](repeating: .zero, count: anatomy.joints.count)
        CreatureMotion.writeWorldPose(of: Creature(id: 1, kind: .crawler, position: position), into: &joints)
        return RenderCreature(id: 1, position: position, kind: .crawler, velocity: .zero, animationState: .idle,
                              animationEntryTick: 0, facing: 1, hitFlashTicks: 0, joints: joints, isFrozen: false)
    }

    private func ambient(_ level: Float) -> RenderLightSource {
        RenderLightSource(id: 0, type: .ambient, position: CellPosition(x: 0, y: 0), color: SIMD3<Float>(1, 1, 1),
                          radius: 1, castsOcclusion: false, intensity: level, shadowSoftness: 0)
    }

    /// Nine cells on her body, a quarter of the way through the flash.
    private func flash(tick: UInt64) -> BlastFlash {
        let cells = (-1...1).flatMap { dy in
            (-1...1).map { dx in CellPosition(x: playerCenter.x + dx, y: playerCenter.y + dy) }
        }
        return BlastFlash(cells: cells, tick: tick - BlastFlash.maxLifetimeTicks / 4)
    }

    private func scene(on stage: WitchStage, lights: [RenderLightSource], snapshot: SimulationSnapshot? = nil,
                       camera: CellPosition? = nil) -> SnapshotBundle {
        stage.bundle(snapshot: snapshot ?? self.snapshot([:]), frame: frame(tick: stage.tick + 1, lights: lights),
                     camera: camera ?? self.camera)
    }

    private func frame(tick: UInt64, lights: [RenderLightSource], witch: RenderWitch? = nil,
                       target: SIMD2<Float>? = nil, creatures: [RenderCreature] = [],
                       emitters: [RenderParticleEmitter] = [], projectiles: [ProjectileSnapshot] = [],
                       debris: [DebrisParticleSnapshot] = [], blastFlash: BlastFlash = BlastFlash(cells: [], tick: 0),
                       pickups: [RenderPickup] = [], boss: RenderBoss? = nil,
                       exitBoundaryRow: Int? = nil) -> RenderFrame {
        RenderFrame(
            creatures: creatures, particleEmitters: emitters, lightSources: lights,
            camera: CameraData(targetCenter: target ?? SIMD2(Float(camera.x), Float(camera.y))), tick: tick,
            projectiles: projectiles, debris: debris, blastFlash: blastFlash, pickups: pickups, boss: boss,
            exitBoundaryRow: exitBoundaryRow, witch: witch ?? RenderWitch(WitchBody(at: player)),
            playerPosition: player
        )
    }

    /// Solid ground under her feet across the view.
    private func floorSnapshot() -> SimulationSnapshot {
        var cells: [CellPosition: Material] = [:]
        for x in (camera.x - 40)...(camera.x + 40) {
            for y in (player.y - 4)..<player.y { cells[CellPosition(x: x, y: y)] = .solid }
        }
        return snapshot(cells)
    }

    /// `cells` over the cells of `base`, or over an empty world. Pitch burns.
    private func snapshot(_ cells: [CellPosition: Material],
                          over base: SimulationSnapshot? = nil) -> SimulationSnapshot {
        var chunks: [ChunkPosition: ChunkSnapshot] = [:]
        for chunk in base?.chunks.fullChunks ?? [] { chunks[chunk.position] = chunk }
        for (position, chunkCells) in Dictionary(grouping: cells, by: { SimulationGrid.locate($0.key).0 }) {
            var materials = chunks[position].map { Array($0.cells) }
                ?? Array(repeating: .empty, count: SimulationGrid.cellCount)
            var thermal = chunks[position].map { Array($0.thermalStates) }
                ?? Array(repeating: .zero, count: SimulationGrid.cellCount)
            for (cell, material) in chunkCells {
                let index = SimulationGrid.locate(cell).1
                materials[index] = material
                thermal[index].isBurning = material == .pitch
            }
            chunks[position] = ChunkSnapshot(position: position, cells: materials, thermalStates: thermal)
        }
        return SimulationSnapshot(tick: base?.tick ?? 4, seed: 1, randomState: 1, chunks: Array(chunks.values),
                                  blastFlash: BlastFlash(cells: [], tick: 0), projectiles: [], debris: [],
                                  rigidBodies: [])
    }

    // MARK: - Comparison

    private func largestDifference(at pixels: [Pixel], _ first: Picture, _ second: Picture) -> Int {
        pixels.reduce(0) { largest, pixel in
            let one = first.pixel(atX: pixel.x, y: pixel.y), other = second.pixel(atX: pixel.x, y: pixel.y)
            return (0..<3).reduce(largest) { max($0, abs(Int(one[$1]) - Int(other[$1]))) }
        }
    }

    private func assertIdentical(_ screen: Picture, _ expected: Picture, _ name: String) {
        XCTAssertEqual(screen.width, expected.width, name)
        XCTAssertEqual(screen.height, expected.height, name)
        let pixels = (0..<screen.height).flatMap { y in (0..<screen.width).map { Pixel(x: $0, y: y) } }
        XCTAssertEqual(largestDifference(at: pixels, screen, expected), 0, name)
    }
}

/// An output pixel, row 0 on top.
private struct Pixel {
    let x: Int
    let y: Int
}

/// RGBA pixels, row 0 on top.
private struct Picture {
    let bytes: [UInt8]
    let width: Int
    var height: Int { bytes.count / 4 / width }

    init(_ bytes: [UInt8], width: Int) {
        self.bytes = bytes
        self.width = width
    }

    func pixel(atX x: Int, y: Int) -> SIMD4<UInt8> {
        let offset = (y * width + x) * 4
        return SIMD4(bytes[offset], bytes[offset + 1], bytes[offset + 2], bytes[offset + 3])
    }

    func brightness(at pixel: Pixel) -> Int {
        let color = self.pixel(atX: pixel.x, y: pixel.y)
        return Int(color.x) + Int(color.y) + Int(color.z)
    }
}

/// What the CPU draws for one frame, and which pixels are hers.
private struct WitchReference {
    let viewport: FixtureViewport
    let image: Picture
    /// The HUD at output resolution, straight alpha.
    let hud: Picture
    let layers: [LayerOutput]
    /// Her picture with nothing in front of it.
    let bare: WitchLayer
    let resolved: WitchLayer

    /// The output pixels on her picture, or on her free hat's, whose texel
    /// `isIncluded` accepts, the ones the HUD covers or the ones it leaves uncovered.
    func pixels(ofHat: Bool = false, underHUD: Bool = false,
                where isIncluded: (_ bare: SIMD4<UInt8>, _ resolved: SIMD4<UInt8>) -> Bool) -> [Pixel] {
        let bareTexels = Picture(ofHat ? bare.hatPixels : bare.pixels, width: WitchRasterizer.width)
        let resolvedTexels = Picture(ofHat ? resolved.hatPixels : resolved.pixels, width: WitchRasterizer.width)
        var pixels: [Pixel] = []
        for y in 0..<image.height {
            for x in 0..<image.width {
                guard let texel = ofHat
                        ? resolved.hatTexel(atX: x, y: y, width: image.width, height: image.height)
                        : resolved.texel(atX: x, y: y, width: image.width, height: image.height),
                      isIncluded(bareTexels.pixel(atX: texel, y: 0), resolvedTexels.pixel(atX: texel, y: 0)),
                      (hud.pixel(atX: x, y: y).w > 0) == underHUD else { continue }
                pixels.append(Pixel(x: x, y: y))
            }
        }
        return pixels
    }

    /// The output pixels of the grid cell at `index`.
    func pixels(inCell index: Int) -> [Pixel] {
        let scale = image.width / viewport.columns
        let left = index % viewport.columns * scale, top = index / viewport.columns * scale
        return (0..<scale * scale).map { Pixel(x: left + $0 % scale, y: top + $0 / scale) }
    }

    /// Alpha of the particle layer in the cell under `pixel`.
    func particleAlpha(at pixel: Pixel) -> UInt8 {
        let scale = image.width / viewport.columns
        return layers[3].pixels[(pixel.y / scale * viewport.columns + pixel.x / scale) * 4 + 3]
    }
}

/// A renderer that draws published frames into an offscreen target.
@MainActor
private final class WitchStage {
    /// What the renderer's callbacks write.
    private final class Callbacks {
        var errors: [String] = []
        var drawn: MTLCommandBuffer?
        var updatesModel = true
    }

    /// The view's longer side in scenario playback, in cells.
    private static let scenarioLongEdgeCells = 64

    let model: GameModel
    let renderer: MetalRenderer
    private let view: InputMetalView
    private let target: MTLTexture
    private let callbacks = Callbacks()
    /// The published bundle that supplies every field a test does not set.
    private(set) var base: SnapshotBundle!

    var tick: UInt64 { base.tick }
    /// Whether drawing a frame also advances the model, as in the app.
    var updatesModel: Bool {
        get { callbacks.updatesModel }
        set { callbacks.updatesModel = newValue }
    }

    init(width: Int = 640, height: Int = 400, isStreamed: Bool = false) throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "No Metal device")
        let storage = InMemorySettingsStorage()
        if isStreamed { storage.set("spawn", forKey: "noirpx.settings.debug.streamedRun") }
        let model = GameModel(settingsStorage: storage, startsSimulationThread: false)
        let callbacks = callbacks
        self.model = model
        renderer = MetalRenderer(
            device: device,
            onError: { callbacks.errors.append($0) },
            onViewport: { _ in },
            onRasterizeTime: { _ in },
            onLightMapTime: { _ in },
            onFrameTime: { _ in },
            onUpdate: { if callbacks.updatesModel { model.update(at: $0) } }
        )
        view = InputMetalView(frame: CGRect(x: 0, y: 0, width: width, height: height))
        view.device = device
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        view.autoResizeDrawable = false
        view.drawableSize = CGSize(width: width, height: height)

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width,
                                                                  height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = device.hasUnifiedMemory ? .shared : .managed
        let target = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        self.target = target
        renderer.frameTargetProvider = { _ in
            FrameTarget(texture: target, finish: { commandBuffer in
                if target.storageMode == .managed, let blit = commandBuffer.makeBlitCommandEncoder() {
                    blit.synchronize(resource: target)
                    blit.endEncoding()
                }
                callbacks.drawn = commandBuffer
            })
        }
        renderer.setGameModel(model, seed: 1)
    }

    /// A stage whose drawable holds the shipping view at `WitchRasterizer.pixelsPerCell`
    /// pixels a cell, on both edges: about 16:10 with an even row count.
    static func texelPerPixel(isStreamed: Bool = false) throws -> WitchStage {
        let columns = FixtureViewport.longEdgeCells
        let rows = (columns * 5 / 8) & ~1
        return try WitchStage(width: columns * WitchRasterizer.pixelsPerCell,
                              height: rows * WitchRasterizer.pixelsPerCell, isStreamed: isStreamed)
    }

    /// Opens a sandbox scenario: its camera is part of the bundle.
    func enterScenario() throws {
        model.handleActionTag(.titleSandbox)
        model.handleActionTag(.sandboxScenario(0))
        model.simulationWorker.pump(steps: 0)
        base = try XCTUnwrap(model.currentBundle)
        XCTAssertNotNil(base.sandbox)
    }

    func startRun(seed: UInt64) throws {
        model.startTitleRun(seed: seed)
        model.simulationWorker.pump(steps: 0)
        model.update(at: 0)
        let deadline = Date(timeIntervalSinceNow: hostTestHangLimit)
        while model.loadingProgress != nil, Date() < deadline {
            model.simulationWorker.pump(steps: 1)
            model.update(at: ProcessInfo.processInfo.systemUptime)
        }
        XCTAssertNil(model.loadingProgress, "the run never left the loading screen")
        base = try XCTUnwrap(model.currentBundle)
    }

    /// `base` at the tick of `frame`, showing `frame` over `snapshot` in a wide
    /// world. `camera` is the scenario's; nil keeps the run's follow camera.
    func bundle(snapshot: SimulationSnapshot, frame: RenderFrame, camera: CellPosition?) -> SnapshotBundle {
        let bundle = base!
        let sandbox = camera.flatMap { camera in
            bundle.sandbox.map {
                SandboxPlaybackState(scenarioId: $0.scenarioId, cameraCenter: camera,
                                     cameraLongEdgeCells: Self.scenarioLongEdgeCells,
                                     completedTicks: $0.completedTicks, durationTicks: $0.durationTicks)
            }
        }
        return SnapshotBundle(
            snapshot: snapshot, character: bundle.character, creatures: bundle.creatures,
            flask: bundle.flask, health: bundle.health, maxHealth: bundle.maxHealth,
            levitationEnergy: bundle.levitationEnergy, runGold: bundle.runGold, runKills: bundle.runKills,
            level: bundle.level, biomeName: bundle.biomeName, sanctuaryState: bundle.sanctuaryState,
            activePerks: bundle.activePerks, activeWand: bundle.activeWand,
            nextWandSlotIndex: bundle.nextWandSlotIndex, secondaryWand: bundle.secondaryWand,
            mana: bundle.mana, maxMana: bundle.maxMana, isCasting: bundle.isCasting,
            isLevelComplete: bundle.isLevelComplete, tick: frame.tick, runStartTick: bundle.runStartTick,
            outcome: bundle.outcome, causeOfDeath: bundle.causeOfDeath,
            worldBounds: FixtureViewport.CellRange(x: -100_000...100_000, y: -100_000...100_000),
            worldSize: bundle.worldSize, worldSpawnY: bundle.worldSpawnY, worldSpawn: bundle.worldSpawn,
            cellsToExit: bundle.cellsToExit, totalSteps: bundle.totalSteps,
            simulatedToWallRatio: bundle.simulatedToWallRatio, seed: bundle.seed,
            runModifiers: bundle.runModifiers, renderFrame: frame, incrementalSnapshot: nil,
            residentChunks: bundle.residentChunks, runGeneration: bundle.runGeneration, sandbox: sandbox,
            playerStatuses: bundle.playerStatuses, inStreamedSanctuary: bundle.inStreamedSanctuary,
            carriedParts: bundle.carriedParts
        )
    }

    /// The pixels the renderer draws for `bundle`, or for the current screen.
    func draw(_ bundle: SnapshotBundle?,
              publishedAt: Double = ProcessInfo.processInfo.systemUptime) async throws -> Picture {
        if let bundle { model.simulationWorker.publishForTesting(bundle, publishedAt: publishedAt) }
        callbacks.drawn = nil
        renderer.draw(in: view)
        let commandBuffer = try XCTUnwrap(callbacks.drawn, "the frame was not drawn")
        await commandBuffer.completed()
        XCTAssertNil(commandBuffer.error)
        if let bundle { XCTAssertEqual(renderer.atlasSyncForTesting?.tick, bundle.tick) }

        var bytes = [UInt8](repeating: 0, count: target.width * target.height * 4)
        bytes.withUnsafeMutableBytes { buffer in
            target.getBytes(buffer.baseAddress!, bytesPerRow: target.width * 4,
                            from: MTLRegionMake2D(0, 0, target.width, target.height), mipmapLevel: 0)
        }
        for offset in stride(from: 0, to: bytes.count, by: 4) { bytes.swapAt(offset, offset + 2) }
        return Picture(bytes, width: target.width)
    }

    /// The CPU picture of `bundle` under the camera the renderer uses for it.
    /// For a run, call it after drawing `bundle`.
    func reference(for bundle: SnapshotBundle, previous: SnapshotBundle? = nil,
                   alpha: Float = 1) throws -> WitchReference {
        let frame = try XCTUnwrap(bundle.renderFrame)
        let follow = bundle.sandbox == nil ? try XCTUnwrap(renderer.followCameraForTesting) : nil
        let center = follow.map {
            CellPosition(x: Int($0.position.x.rounded()), y: Int($0.position.y.rounded()))
        }
        let viewport = try XCTUnwrap(MetalRenderer.worldViewport(
            drawableSize: view.drawableSize, followCenter: center ?? CellPosition(x: 0, y: 0),
            sandbox: bundle.sandbox, worldBounds: bundle.worldBounds))
        // Whole pixels, so that every texel lands where the CPU puts it.
        XCTAssertEqual(viewport.x, 0)
        XCTAssertEqual(viewport.y, 0)
        XCTAssertEqual(Int(viewport.width), target.width)
        XCTAssertEqual(Int(viewport.height), target.height)
        XCTAssertEqual(viewport.scale, viewport.scale.rounded())
        XCTAssertGreaterThanOrEqual(viewport.scale, 4)

        let camera = RenderCamera(
            position: follow?.position ?? SIMD2(Float(viewport.center.x), Float(viewport.center.y)),
            zoom: follow?.zoom ?? 1, columns: viewport.columns, rows: viewport.rows,
            longEdgeCells: max(viewport.columns, viewport.rows))
        let layers = RenderGraph.defaultGraph.execute(frame: frame, viewport: viewport, camera: camera,
                                                      snapshot: bundle.snapshot)
        let image = RenderGraph.image(
            layers, viewport: viewport, frame: frame, camera: camera, snapshot: bundle.snapshot,
            ambient: frame.ambientLevel, width: target.width, height: target.height,
            previousFrame: previous?.renderFrame, interpolationAlpha: alpha)

        var scratch = [UInt8](repeating: 0, count: viewport.columns * viewport.rows * 4)
        let flash = FixturePixels.applyBlastFlash(
            frame.blastFlash, frameTick: frame.tick, to: &scratch, columns: viewport.columns, rows: viewport.rows,
            cameraX: viewport.center.x, cameraY: viewport.center.y)
        let resolved = RenderGraph.witchLayer(
            layers, viewport: viewport, frame: frame, camera: camera, snapshot: bundle.snapshot, flash: flash,
            previousFrame: previous?.renderFrame, interpolationAlpha: alpha)
        var bare = WitchLayer()
        bare.draw(frame.drawnWitch(previous: previous?.renderFrame, alpha: alpha), cameraX: viewport.center.x,
                  cameraY: viewport.center.y, columns: viewport.columns, rows: viewport.rows)

        return WitchReference(viewport: viewport, image: Picture(image, width: target.width), hud: try hud(),
                              layers: layers, bare: bare, resolved: resolved)
    }

    /// The HUD over the whole target, each canvas pixel repeated.
    private func hud() throws -> Picture {
        let canvas = try XCTUnwrap(HUDCanvas(destinationWidth: target.width, destinationHeight: target.height))
        var gameUI = GameUI.standard(canvas: canvas)
        let overlay = DisplayListRaster.overlay(gameUI.displayList(state: try XCTUnwrap(model.displayState)))
        return Picture(upscaleNearest(overlay, fromWidth: canvas.width, fromHeight: canvas.height,
                                      toWidth: target.width, toHeight: target.height), width: target.width)
    }

    /// The renderer reported one message per entry of `expected`, containing it.
    func assertErrors(_ expected: [String], _ label: String = "") async throws {
        // Error callbacks arrive through the main queue.
        // Timing assertion: no other renderer error within 1 s.
        try await Task.sleep(nanoseconds: 1_000_000_000)
        XCTAssertEqual(callbacks.errors.count, expected.count, "\(label): \(callbacks.errors)")
        for (message, part) in zip(callbacks.errors, expected) {
            XCTAssertTrue(message.contains(part), "\(label): \(message)")
        }
    }
}
