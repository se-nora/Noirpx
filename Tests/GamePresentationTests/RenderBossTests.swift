import XCTest
@testable import GamePresentation
@testable import SimulationCore
import Foundation

/// The boss body and attack marks: content, parity between every pixel path,
/// visibility through a whole windup, and the exit marker of a boss level.
final class RenderBossTests: XCTestCase {
    private static let worldWidth = 160
    private static let worldHeight = 128
    private let arena = BossArena(originX: 28, originY: worldHeight / 16 - BossArena.wallThickness, mirrored: false)

    // MARK: - Support

    /// A run in an authored world with the arena, the player standing on its main floor.
    private func makeRun() throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for y in 0..<Self.worldHeight {
            for x in 0..<Self.worldWidth {
                let position = CellPosition(x: x, y: y)
                let outside: Material = y < arena.originY + BossArena.mainFloorRow ? .solid : .empty
                cells[position] = arena.material(at: position) ?? outside
            }
        }
        let start = arena.bodyOrigin(column: 45, row: BossArena.mainFloorRow, bodyWidth: FixtureCharacter.width)
        var run = try CaveRun.authored(seed: 5, width: Self.worldWidth, height: Self.worldHeight, cells: cells,
                                       playerPosition: start)
        try run.attachBoss(arena: arena)
        return run
    }

    private func makeBoss(health: Int = BossEncounter.maxHealth, status: BossEncounter.Status = .engaged,
                          stage: BossEncounter.Stage = .recover, stageTicksRemaining: Int = 10,
                          patternIndex: Int = 0, target: CellPosition? = nil, hitFlash: Int = 0,
                          position: CellPosition? = nil) -> BossEncounter {
        BossEncounter(arena: arena, status: status, health: health, position: position ?? arena.bossHome, stage: stage,
                      stageTicksRemaining: stageTicksRemaining, patternIndex: patternIndex, target: target,
                      hitFlashTicksRemaining: hitFlash, addIds: [], rewardPickupIds: [])
    }

    private func viewport(_ run: CaveRun, side: Int = 140) -> FixtureViewport {
        FixtureViewport(drawableWidth: Double(side), drawableHeight: Double(side), center: run.character.cameraCenter,
                        longEdgeCells: side, worldBounds: nil)!
    }

    private func camera(_ run: CaveRun, _ viewport: FixtureViewport) -> RenderCamera {
        RenderCamera(position: SIMD2<Float>(Float(viewport.center.x), Float(viewport.center.y)),
                     columns: viewport.columns, rows: viewport.rows,
                     longEdgeCells: max(viewport.columns, viewport.rows))
    }

    private func frame(_ run: CaveRun, boss: BossEncounter?, creatures: [Creature] = []) -> RenderFrame {
        let snapshot = run.simulation.snapshot
        var animationTracking = CreatureAnimationTracking()
        return RenderFrameBuilder.make(
            snapshot: snapshot, character: run.character, witch: nil, creatures: creatures,
            blastFlash: snapshot.blastFlash, projectileSnapshots: snapshot.projectiles,
            debrisSnapshots: snapshot.debris, rigidBodySnapshots: snapshot.rigidBodies,
            animationTracking: &animationTracking, boss: boss, exitBoundaryRow: run.exitBoundaryRow
        )
    }

    private func composite(_ run: CaveRun, _ frame: RenderFrame, _ viewport: FixtureViewport,
                           lighting: CompositeLighting = .unlit) -> [UInt8] {
        let camera = camera(run, viewport)
        let layers = RenderGraph.executeHeadless(frame: frame, viewport: viewport, camera: camera,
                                                 snapshot: run.simulation.snapshot)
        return RenderGraph.composite(layers, viewport: viewport, frame: frame, camera: camera, lighting: lighting)
    }

    private func figures(_ run: CaveRun, _ frame: RenderFrame,
                         _ viewport: FixtureViewport) -> [CreatureFigureFixture.WindowPicture] {
        let camera = camera(run, viewport)
        let layers = RenderGraph.executeHeadless(frame: frame, viewport: viewport, camera: camera,
                                                 snapshot: run.simulation.snapshot)
        return CreatureFigureFixture.windowPictures(of: RenderGraph.figureLayer(
            layers, viewport: viewport, frame: frame, camera: camera, flash: nil))
    }

    private func pixel(_ pixels: [UInt8], at cell: CellPosition, _ viewport: FixtureViewport) -> [UInt8] {
        let x = cell.x - viewport.center.x + viewport.columns / 2
        let y = viewport.rows / 2 - 1 - cell.y + viewport.center.y
        let base = (y * viewport.columns + x) * 4
        return Array(pixels[base..<base + 4])
    }

    private func bytes(_ color: UInt32) -> [UInt8] {
        withUnsafeBytes(of: color.littleEndian) { Array($0) }
    }

    /// A phase whose pattern has the attack, and the attack's place in it.
    private func patternPlace(of kind: BossEncounter.AttackKind) throws -> (health: Int, index: Int) {
        let healths = [BossEncounter.maxHealth, BossEncounter.maxHealth * 2 / 3, BossEncounter.maxHealth / 3]
        let places = healths.compactMap { health in
            BossEncounter.pattern(phase: makeBoss(health: health).phase).firstIndex(of: kind).map { (health, $0) }
        }
        return try XCTUnwrap(places.first, "no phase uses \(kind)")
    }

    // MARK: - Body

    func testGlyphFillsTheBossBodyAndExceedsEveryCreatureBody() throws {
        let boss = try XCTUnwrap(RenderBoss(makeBoss()))
        XCTAssertEqual(Set(boss.glyph.map(\.dx)), Set(0..<BossArena.bossBodyWidth))
        XCTAssertEqual(Set(boss.glyph.map(\.dy)), Set(0..<BossArena.bossBodyHeight))
        XCTAssertEqual(Set(boss.glyph.map { CellPosition(x: $0.dx, y: $0.dy) }).count, boss.glyph.count)
        XCTAssertTrue(boss.glyph.allSatisfy { $0.color >> 24 == 0xff }, "a body cell is not opaque")
        for kind in Creature.Kind.allCases {
            let body = species(for: kind)
            XCTAssertGreaterThan(BossArena.bossBodyWidth, body.width, "\(kind)")
            XCTAssertGreaterThan(BossArena.bossBodyHeight, body.height, "\(kind)")
            XCTAssertGreaterThan(boss.glyph.count, body.width * body.height, "\(kind)")
        }
    }

    func testBodyColourFollowsPhaseAndHitFlash() throws {
        func colours(health: Int, hitFlash: Int = 0) throws -> Set<UInt32> {
            Set(try XCTUnwrap(RenderBoss(makeBoss(health: health, hitFlash: hitFlash))).glyph.map(\.color))
        }
        let phases = try [240, 160, 80].map { try colours(health: $0) }
        for (index, colourSet) in phases.enumerated() {
            XCTAssertTrue(colourSet.contains(RenderBoss.bodyColor(phase: index + 1)), "phase \(index + 1)")
            for other in phases.indices where other != index {
                XCTAssertFalse(phases[other].contains(RenderBoss.bodyColor(phase: index + 1)))
            }
        }
        let flash = try colours(health: 240, hitFlash: Creature.hitFlashDurationTicks)
        XCTAssertTrue(flash.contains(0xffffffff))
        XCTAssertFalse(flash.contains(RenderBoss.bodyColor(phase: 1)))
        XCTAssertNotEqual(try colours(health: 240, hitFlash: 1), phases[0])
    }

    func testDefeatedBossIsNotDrawn() throws {
        let run = try makeRun()
        let defeated = frame(run, boss: makeBoss(health: 0, status: .defeated))
        XCTAssertNil(defeated.boss)
        XCTAssertEqual(defeated, frame(run, boss: nil), "a defeated boss leaves lights or marks")
        XCTAssertGreaterThan(frame(run, boss: makeBoss()).lightSources.count, defeated.lightSources.count)
    }

    // MARK: - Attack marks

    func testMarksDifferPerAttackAndStrikesFillTheirAreas() throws {
        let target = try makeRun().character.position
        var patterns: [[CellPosition]] = []
        var colours: Set<UInt32> = []
        for kind in BossEncounter.AttackKind.allCases {
            let windup = try XCTUnwrap(RenderBoss(makeBoss(stage: .windup(kind), stageTicksRemaining: kind.windupTicks,
                                                           target: target)))
            let attack = try XCTUnwrap(windup.attack)
            XCTAssertFalse(attack.isStriking)
            let area = attack.areas.reduce(0) { $0 + $1.width * $1.height }
            XCTAssertFalse(windup.attackCells.isEmpty, "\(kind)")
            XCTAssertLessThan(windup.attackCells.count, area, "the windup of \(kind) looks like its strike")
            let first = try XCTUnwrap(attack.areas.first)
            patterns.append(windup.attackCells.filter(first.contains).map {
                CellPosition(x: $0.x - first.minX, y: $0.y - first.minY)
            })
            colours.insert(RenderBoss.attackColor(kind))

            let strike = try XCTUnwrap(RenderBoss(makeBoss(stage: .strike(kind), stageTicksRemaining: 1, target: target)))
            XCTAssertEqual(strike.attackCells.count, area, "\(kind)")
        }
        XCTAssertEqual(colours.count, BossEncounter.AttackKind.allCases.count)
        XCTAssertEqual(Set(patterns).count, patterns.count, "two attacks share a mark pattern")
    }

    /// F4: every published tick of a windup shows marks, also after lighting,
    /// and none of them hurts the player.
    func testMarksAreVisibleForTheWholeWindupWithoutDamage() throws {
        for kind in BossEncounter.AttackKind.allCases {
            let place = try patternPlace(of: kind)
            var run = try makeRun()
            run.boss = makeBoss(health: place.health, stageTicksRemaining: 1, patternIndex: place.index)
            let health = run.healthThousandths
            var windupTicks = 0
            try run.advance(input: CharacterInput())
            while run.boss?.stage == .windup(kind) {
                windupTicks += 1
                let label = "\(kind) windup tick \(windupTicks)"
                XCTAssertEqual(run.healthThousandths, health, label)
                let frame = frame(run, boss: run.boss)
                let boss = try XCTUnwrap(frame.boss)
                let body = Set(boss.glyph.map {
                    CellPosition(x: boss.position.x + $0.dx, y: boss.position.y + $0.dy)
                })
                let marks = boss.attackCells.filter { !body.contains($0) }
                XCTAssertGreaterThanOrEqual(marks.count, 12, label)
                let viewport = viewport(run)
                let unlit = composite(run, frame, viewport)
                let lit = composite(run, frame, viewport,
                                    lighting: .lit(ambient: RenderLightSource.defaultAmbientLevel))
                let colour = bytes(RenderBoss.attackColor(kind))
                let brightest = Int(try XCTUnwrap(colour.prefix(3).max()))
                XCTAssertTrue(marks.allSatisfy { pixel(unlit, at: $0, viewport) == colour }, label)
                XCTAssertTrue(marks.allSatisfy { Int(pixel(lit, at: $0, viewport).prefix(3).max() ?? 0) * 2 >= brightest },
                              "\(label): marks are dark")
                try run.advance(input: CharacterInput())
            }
            XCTAssertEqual(windupTicks, kind.windupTicks, "\(kind)")
        }
    }

    // MARK: - Pixel paths

    /// With `NOIRPX_BOSS_STILLS` set to an absolute directory, also writes each
    /// lit image as a PNG.
    func testEveryPixelPathDrawsTheSameBoss() throws {
        var run = try makeRun()
        try run.advance(input: CharacterInput())
        let snapshot = run.simulation.snapshot
        let target = run.character.position
        var cases: [(name: String, boss: BossEncounter)] = [
            ("dormant", makeBoss(status: .dormant)),
            ("hit", makeBoss(hitFlash: Creature.hitFlashDurationTicks / 2)),
        ]
        for kind in BossEncounter.AttackKind.allCases {
            let health = try patternPlace(of: kind).health
            cases.append(("\(kind)-windup", makeBoss(health: health, stage: .windup(kind), target: target)))
            cases.append(("\(kind)-strike", makeBoss(health: health, stage: .strike(kind), stageTicksRemaining: 1,
                                                     target: target)))
        }
        // A crawler half behind the left edge of the body.
        let creatures = [Creature(id: 1, kind: .crawler,
                                  position: CellPosition(x: arena.bossHome.x - 2, y: arena.bossHome.y + 4))]
        let stills = ProcessInfo.processInfo.environment["NOIRPX_BOSS_STILLS"]
        // The small viewport cuts the body and the marks at its edges.
        for side in [140, 30] {
            let viewport = viewport(run, side: side)
            let without = composite(run, frame(run, boss: nil), viewport)
            let uncovered = figures(run, frame(run, boss: nil, creatures: creatures), viewport)
            for (name, boss) in cases {
                let frame = frame(run, boss: boss, creatures: creatures)
                let raster = FixturePixels.rasterize(snapshot: snapshot, viewport: viewport, character: run.character,
                                                     creatures: creatures, boss: boss, frame: snapshot.tick)
                let frameRaster = FixturePixels.rasterizeFromRenderFrame(renderFrame: frame, viewport: viewport,
                                                                         camera: camera(run, viewport),
                                                                         snapshot: snapshot)
                let fixture = raster.pixels, fromFrame = frameRaster.pixels
                let graph = composite(run, frame, viewport)
                XCTAssertTrue(fixture == fromFrame, "\(name) at \(side): rasterize and rasterizeFromRenderFrame differ")
                XCTAssertTrue(graph == fromFrame, "\(name) at \(side): RenderGraph and rasterizeFromRenderFrame differ")
                XCTAssertFalse(graph == without, "\(name) at \(side): nothing is drawn")
                let covered = figures(run, frame, viewport)
                XCTAssertEqual(CreatureFigureFixture.windowPictures(of: raster.figures), covered, "\(name) at \(side)")
                XCTAssertEqual(CreatureFigureFixture.windowPictures(of: frameRaster.figures), covered, "\(name) at \(side)")
                if side == 140 { XCTAssertNotEqual(covered, uncovered, "\(name): the boss is behind the creature") }
                if side == 140, let stills {
                    try FileManager.default.createDirectory(atPath: stills, withIntermediateDirectories: true)
                    try PNGWriter.write(composite(run, frame, viewport,
                                                  lighting: .lit(ambient: RenderLightSource.defaultAmbientLevel)),
                                        width: viewport.columns, height: viewport.rows,
                                        to: (stills as NSString).appendingPathComponent("\(name).png"))
                }
            }
        }
    }

    func testBossIsNotInterpolated() throws {
        var run = try makeRun()
        let home = arena.bossHome
        let previous = frame(run, boss: makeBoss(position: CellPosition(x: home.x - 4, y: home.y)))
        try run.advance(input: CharacterInput())
        let current = frame(run, boss: makeBoss())
        XCTAssertLessThan(previous.tick, current.tick)
        let blended = EntityInterpolation.blend(previous: previous, current: current, alpha: 0.5)
        XCTAssertEqual(blended.boss, current.boss)
        XCTAssertNotNil(blended.boss)
    }

    // MARK: - Exit marker

    /// E1: the marker is absent while the boss lives and back after it.
    func testExitMarkerIsAbsentUntilTheBossIsDefeated() throws {
        func markerCells(_ run: CaveRun) -> Int {
            let viewport = viewport(run)
            let pixels = composite(run, frame(run, boss: run.boss), viewport)
            let colour = [ExitBandMarker.color.r, ExitBandMarker.color.g, ExitBandMarker.color.b, 255]
            let left = viewport.center.x - viewport.columns / 2
            return (left..<(left + viewport.columns)).filter {
                pixel(pixels, at: CellPosition(x: $0, y: run.exitBandY), viewport) == colour
            }.count
        }
        var run = try makeRun()
        XCTAssertEqual(markerCells(run), 0, "dormant")
        try run.advance(input: CharacterInput())
        XCTAssertEqual(run.boss?.status, .engaged)
        XCTAssertEqual(markerCells(run), 0, "engaged")

        let boss = try XCTUnwrap(run.boss)
        run.testInjectDamage(projectilePaths: [(projectileId: 9_999, cells: [boss.position], damageType: .physical,
                                                damageBonus: boss.health, owner: .player)], explosions: [])
        run.advanceBoss()
        run.testInjectDamage(projectilePaths: [], explosions: [])
        XCTAssertEqual(run.boss?.status, .defeated)
        XCTAssertGreaterThan(markerCells(run), 0, "defeated")
    }
}
