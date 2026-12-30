@testable import CaptureComparison
@testable import GamePresentation
@testable import SimulationCore
import XCTest

/// What covers a creature and what does not, in both CPU pictures: the capture
/// tool's `LitScene` over `FixturePixels`, and `RenderGraph.image`.
final class CreatureOcclusionTests: XCTestCase {
    private static let columns = 64, rows = 48
    private let camera = RenderCamera(position: .zero, columns: columns, rows: rows, longEdgeCells: columns)
    private let place = CellPosition(x: 4, y: -3)
    private let width = columns * FigureCanvas.pixelsPerCell
    private let height = rows * FigureCanvas.pixelsPerCell

    /// A boss covers one side of the figure, a pickup the other, and a projectile
    /// and a particle lie behind its middle.
    func testBossAndPickupCoverAFigureThatCoversProjectilesAndParticles() throws {
        let creature = Creature(id: 1, kind: .burstback, position: place)
        var joints = [FixedPoint](repeating: .zero, count: CreatureAnatomy.anatomy(for: creature.kind).joints.count)
        CreatureMotion.writeWorldPose(of: creature, into: &joints)
        let figure = RenderCreature(id: creature.id, position: place, kind: creature.kind, velocity: .zero,
                                    animationState: .idle, animationEntryTick: 0, facing: 1, hitFlashTicks: 0,
                                    joints: joints, isFrozen: false)
        let boss = try XCTUnwrap(RenderBoss(BossEncounter(
            arena: BossArena(originX: 0, originY: 0, mirrored: false), status: .engaged,
            health: BossEncounter.maxHealth,
            position: CellPosition(x: place.x - BossArena.bossBodyWidth + 1, y: place.y - BossArena.bossBodyHeight / 2),
            stage: .recover, stageTicksRemaining: 10, patternIndex: 0, target: nil, hitFlashTicksRemaining: 0,
            addIds: [], rewardPickupIds: [])))
        let pickup = RenderPickup(PickupEntity(id: 1, drop: .gold(amount: 5), position: CellPosition(
            x: place.x + creature.width - 2, y: place.y + 1)))
        let middle = CellPosition(x: place.x + creature.width / 2, y: place.y + creature.height / 2)
        let projectile = ProjectileSnapshot(
            id: 1, blueprintId: "firebolt", position: .fromCells(x: middle.x, y: middle.y), velocity: .zero,
            gravityFactor: 1, maxSpeed: 256, lifetimeTicks: 100, age: 0, hasImpacted: false)
        let particle = DebrisParticleSnapshot(from: DebrisParticle(
            id: 1, material: .sand, position: .fromCells(x: middle.x, y: middle.y - 1), velocity: .zero,
            gravityFactor: 128, lifetimeTicks: 120))

        let everything = try picture(creatures: [figure], projectiles: [projectile], debris: [particle],
                                     pickups: [pickup], boss: boss)
        let withoutFigure = try picture(projectiles: [projectile], debris: [particle], pickups: [pickup], boss: boss)
        let nothingBehind = try picture(creatures: [figure], pickups: [pickup], boss: boss)
        let figureAlone = try picture(creatures: [figure])
        let empty = try picture()

        let painted = difference(figureAlone, empty)
        for (name, front) in [("boss", try picture(boss: boss)), ("pickup", try picture(pickups: [pickup]))] {
            let covered = painted.intersection(difference(front, empty))
            XCTAssertGreaterThanOrEqual(covered.count, 16, "the \(name) does not cover the figure")
            XCTAssertLessThan(covered.count, painted.count, name)
            XCTAssertTrue(covered.isDisjoint(with: difference(everything, withoutFigure)),
                          "the figure shows through the \(name)")
        }
        for (name, behind) in [("projectile", try picture(projectiles: [projectile])),
                               ("particle", try picture(debris: [particle]))] {
            let covered = painted.intersection(difference(behind, empty))
            XCTAssertGreaterThanOrEqual(covered.count, 8, "the \(name) is not behind the figure")
            XCTAssertTrue(covered.isDisjoint(with: difference(everything, nothingBehind)), "the \(name) cuts the figure")
        }
    }

    /// The picture of a lit scene, the same bytes from both paths.
    private func picture(creatures: [RenderCreature] = [], projectiles: [ProjectileSnapshot] = [],
                         debris: [DebrisParticleSnapshot] = [], pickups: [RenderPickup] = [], boss: RenderBoss? = nil,
                         file: StaticString = #filePath, line: UInt = #line) throws -> [UInt8] {
        let ambient: Float = 0.4
        let viewport = try XCTUnwrap(FixtureViewport(drawableWidth: Double(width), drawableHeight: Double(height),
                                                     longEdgeCells: Self.columns), file: file, line: line)
        let light = RenderLightSource(
            id: 1, type: .point, position: CellPosition(x: place.x, y: place.y + 6), color: SIMD3<Float>(1, 0.8, 0.5),
            radius: 20, castsOcclusion: false, intensity: 0.5, shadowSoftness: 0)
        let frame = RenderFrame(
            creatures: creatures, particleEmitters: [], lightSources: [light],
            camera: CameraData(targetCenter: .zero), tick: 1, projectiles: projectiles, debris: debris, pickups: pickups,
            boss: boss, playerPosition: CellPosition(x: -25, y: -20))

        let layers = RenderGraph.executeHeadless(frame: frame, viewport: viewport, camera: camera)
        let graph = RenderGraph.image(layers, viewport: viewport, frame: frame, camera: camera, snapshot: nil,
                                      ambient: ambient, width: width, height: height)
        let lightMap = FixturePixels.lightMapFromRenderFrame(renderFrame: frame, viewport: viewport, camera: camera,
                                                             residentChunks: nil)
        let capture = LitScene(
            raster: FixturePixels.rasterizeFromRenderFrame(renderFrame: frame, viewport: viewport, camera: camera),
            lightMap: lightMap, viewport: viewport, ambient: ambient).image(width: width, height: height)
        XCTAssertEqual(difference(capture, graph).count, 0, "the two pictures differ", file: file, line: line)
        return graph
    }

    /// The pixels in which two pictures differ.
    private func difference(_ first: [UInt8], _ second: [UInt8]) -> Set<Int> {
        Set((0..<width * height).filter { first[$0 * 4..<$0 * 4 + 4] != second[$0 * 4..<$0 * 4 + 4] })
    }
}
