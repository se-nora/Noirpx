import WorldTestSupport
import XCTest
@testable import SimulationCore

/// The painted blast: one explosion of the brush radius, outside the per-tick
/// cell cap, with power `paintedBlastPower(radius:)`.
final class PaintedBlastTests: XCTestCase {
    private func p(_ x: Int, _ y: Int) -> CellPosition { .init(x: x, y: y) }

    private func fill(_ sim: inout Simulation, _ material: Material, x: ClosedRange<Int>, y: ClosedRange<Int>) {
        for cellY in y {
            for cellX in x {
                sim.set(material, at: p(cellX, cellY), thermal: .zero)
            }
        }
    }

    /// `material` out to three cells past the blast disk, boxed in by rock so
    /// that powders cannot move before the blast.
    private func block(_ material: Material, radius: Int) -> Simulation {
        var sim = Simulation(seed: 1)
        let extent = radius + 4
        fill(&sim, .solid, x: -extent...extent, y: -extent...extent)
        fill(&sim, material, x: -(extent - 1)...(extent - 1), y: -(extent - 1)...(extent - 1))
        return sim
    }

    private func detonate(_ sim: inout Simulation, radius: Int) throws {
        XCTAssertTrue(try sim.enqueuePaintedBlast(center: p(0, 0), radius: radius, tick: sim.currentTick + 1))
        try sim.advance()
    }

    /// Offsets within `extent` of the origin whose material satisfies `matches`.
    private func cells(_ sim: Simulation, extent: Int, where matches: (Material) -> Bool) -> [CellPosition] {
        var found: [CellPosition] = []
        for y in -extent...extent {
            for x in -extent...extent where matches(sim.material(at: p(x, y))) {
                found.append(p(x, y))
            }
        }
        return found
    }

    func testChangesStopAtTheBrushRadiusAndReachIt() throws {
        for radius in [1, 10, 32, 128] {
            var sim = block(.sand, radius: radius)
            try detonate(&sim, radius: radius)
            let changed = cells(sim, extent: radius + 3) { $0 != .sand }
            XCTAssertTrue(changed.allSatisfy { $0.x * $0.x + $0.y * $0.y <= radius * radius }, "radius \(radius)")
            XCTAssertTrue(changed.contains { $0.x * $0.x + $0.y * $0.y == radius * radius }, "radius \(radius)")
        }
    }

    func testRockRemovalGrowsWithTheRadiusAndReachesMostOfIt() throws {
        var previous = 0
        for radius in [1, 10, 32, 128] {
            var sim = block(.solid, radius: radius)
            try detonate(&sim, radius: radius)
            func isRemoved(_ material: Material) -> Bool { material != .solid && material != .sand }
            let removed = cells(sim, extent: radius + 3, where: isRemoved).count
            XCTAssertGreaterThan(removed, previous, "radius \(radius)")
            previous = removed
            guard radius > 1 else { continue }
            let reach = (3 * radius + 3) / 4
            for cell in [p(reach, 0), p(-reach, 0), p(0, reach), p(0, -reach)] {
                XCTAssertTrue(isRemoved(sim.material(at: cell)), "radius \(radius) at \(cell)")
            }
        }
    }

    func testTheLargestBlastDestroysItsWholeDiskInOneTick() throws {
        let radius = BrushShape.maxRadius
        var sim = block(.sand, radius: radius)
        try detonate(&sim, radius: radius)
        let changed = cells(sim, extent: radius) { $0 != .sand }
        let diskArea = Double.pi * Double(radius * radius)
        XCTAssertGreaterThan(Double(changed.count), diskArea * 0.99)
        let sectors = [
            changed.filter { $0.y > abs($0.x) }.count,
            changed.filter { -$0.y > abs($0.x) }.count,
            changed.filter { $0.x > abs($0.y) }.count,
            changed.filter { -$0.x > abs($0.y) }.count,
        ]
        let largest = sectors.max() ?? 0
        let smallest = sectors.min() ?? 0
        XCTAssertLessThanOrEqual(largest - smallest, largest / 50, "sectors \(sectors)")
    }

    func testGunpowderBlastIsDeterministicAndKeepsTheChainAndDebrisCaps() throws {
        let radius = BrushShape.maxRadius
        var results: [[CellPosition]] = []
        for _ in 0..<2 {
            var sim = block(.gunpowder, radius: radius)
            let audio = MockAudioPlayback()
            sim.audioPlayback = audio
            try detonate(&sim, radius: radius)
            let explosions = audio.recordedCalls().filter {
                if case .explosion = $0 { return true }
                return false
            }
            XCTAssertGreaterThan(explosions.count, 1, "gunpowder must chain")
            XCTAssertLessThanOrEqual(explosions.count, 1 + maxChainDepth)
            XCTAssertTrue(sim.pendingExplosions.isEmpty)
            XCTAssertLessThanOrEqual(sim.snapshot.debris.count, maxDebrisPerExplosion)
            results.append(cells(sim, extent: radius + 3) { $0 == .empty })
        }
        XCTAssertEqual(results[0], results[1])
    }

    /// A stroke and the largest blast on one tick in mixed material, run twice:
    /// every cell and every debris particle agrees on every tick after it.
    func testTheLargestBlastReplaysIdenticallyWithDebrisInFlight() throws {
        let radius = BrushShape.maxRadius
        let extent = radius + 4
        func replay() throws -> (materials: [[SimulationCore.Material]], debris: [[DebrisParticleSnapshot]]) {
            var sim = block(.solid, radius: radius)
            fill(&sim, .sand, x: -90 ... -40, y: -60...60)
            fill(&sim, .water, x: -39...0, y: -60...60)
            fill(&sim, .gunpowder, x: 20...60, y: -30...30)
            try sim.enqueuePaintStroke(PaintStroke(from: p(-20, 0), to: p(40, 10), radius: 6, material: .solid),
                                       tick: 1)
            XCTAssertTrue(try sim.enqueuePaintedBlast(center: p(0, 0), radius: radius, tick: 1))
            var materials: [[SimulationCore.Material]] = []
            var debris: [[DebrisParticleSnapshot]] = []
            for _ in 0..<5 {
                try sim.advance()
                var tickMaterials: [SimulationCore.Material] = []
                for y in -extent...extent {
                    for x in -extent...extent {
                        tickMaterials.append(sim.material(at: p(x, y)))
                    }
                }
                materials.append(tickMaterials)
                debris.append(sim.snapshot.debris)
            }
            return (materials, debris)
        }

        let first = try replay()
        let second = try replay()
        for tick in first.materials.indices {
            XCTAssertTrue(first.materials[tick] == second.materials[tick], "cells differ at tick \(tick + 1)")
            XCTAssertEqual(first.debris[tick], second.debris[tick], "tick \(tick + 1)")
            XCTAssertLessThanOrEqual(first.debris[tick].count, maxDebrisPerExplosion, "tick \(tick + 1)")
        }
        XCTAssertFalse(first.debris[0].isEmpty, "a rock blast must spawn debris for the limit to be tested")
    }

    func testOnlyOneBlastIsQueuedPerTick() throws {
        var sim = block(.sand, radius: 10)
        XCTAssertTrue(try sim.enqueuePaintedBlast(center: p(0, 0), radius: 1, tick: 1))
        XCTAssertFalse(try sim.enqueuePaintedBlast(center: p(0, 0), radius: 10, tick: 1))
        XCTAssertTrue(sim.hasPendingBrushWork)
        try sim.advance()
        XCTAssertFalse(sim.hasPendingBrushWork)
        XCTAssertEqual(sim.material(at: p(5, 0)), .sand)
    }

    func testABlastForAPastTickIsRejected() throws {
        var sim = Simulation(seed: 1)
        XCTAssertThrowsError(try sim.enqueuePaintedBlast(center: p(0, 0), radius: 4, tick: 0)) { error in
            XCTAssertEqual(error as? SimulationError, .commandTickNotInFuture)
        }
        XCTAssertFalse(sim.hasPendingBrushWork)
    }

    // MARK: Cave run damage

    private struct BlastSite {
        var run: CaveRun
        let center: CellPosition
        let creatureId: UInt64
    }

    /// A cave run with a broodmite three cells from a blast center that lies
    /// `radius - 2` cells to one side of the character. Its floor survives the
    /// blast: a ground walker that loses support dies before it takes damage.
    private func blastSite(radius: Int) throws -> BlastSite {
        var run = try CaveRun(seed: DailyWorld.seed)
        let body = run.character.bodyRect
        let distance = radius - 2
        let side = body.maxX + distance + 16 <= run.world.extents.maxX ? 1 : -1
        let center = p(side > 0 ? body.maxX + distance : body.minX - distance, body.minY + 1)
        let offset = Creature(id: 0, kind: .broodmite, position: p(0, 0), direction: 1).center
        let position = p(center.x - side * 3 - offset.x, center.y - offset.y)
        run.mutateSimulation { sim in
            fill(&sim, .empty, x: (center.x - 14)...(center.x + 14), y: (position.y)...(position.y + 14))
            fill(&sim, .sanctuaryWall, x: (center.x - 14)...(center.x + 14), y: (position.y - 2)...(position.y - 1))
        }
        let creatureId = try XCTUnwrap(run.requestCreatureSpawn(kind: .broodmite, at: position))
        return BlastSite(run: run, center: center, creatureId: creatureId)
    }

    func testCaveRunBlastDamagesCreatureAndPlayerAndSparesSanctuaryWall() throws {
        let radius = 10
        var site = try blastSite(radius: radius)
        let wall = p(site.center.x, site.center.y + 4)
        site.run.mutateSimulation { $0.set(.sanctuaryWall, at: wall, thermal: .zero) }
        let creatureHealth = try XCTUnwrap(site.run.creature(id: site.creatureId)).health
        let playerHealth = site.run.health

        XCTAssertTrue(try site.run.enqueuePaintedBlast(center: site.center, radius: radius))
        XCTAssertFalse(try site.run.enqueuePaintedBlast(center: site.center, radius: radius))
        try site.run.advance(horizontal: 0, jump: false)

        let creature = try XCTUnwrap(site.run.creature(id: site.creatureId))
        XCTAssertLessThan(creature.health, creatureHealth)
        XCTAssertEqual(site.run.health, playerHealth - 45)
        XCTAssertEqual(site.run.lastDamageCause, .explosion)
        var wallMaterial = Material.empty
        site.run.mutateSimulation { wallMaterial = $0.material(at: wall) }
        XCTAssertEqual(wallMaterial, .sanctuaryWall)
    }

    /// The painted blast is the first event of the tick's list, and the gunpowder
    /// chains it sets off lie out of the player's reach: the player takes the
    /// painted blast's damage and nothing from the chains.
    func testPaintedBlastLeadsTheTickAndOutOfReachChainsSpareThePlayer() throws {
        let radius = 10
        var site = try blastSite(radius: radius)
        let side = site.center.x > site.run.character.position.x ? 1 : -1
        let creatureY = try XCTUnwrap(site.run.creature(id: site.creatureId)).position.y
        let powder = [p(site.center.x + side * 6, creatureY), p(site.center.x + side * 7, creatureY)]
        site.run.mutateSimulation { sim in
            for cell in powder {
                sim.set(.gunpowder, at: cell, thermal: .zero)
            }
        }
        let audio = MockAudioPlayback()
        site.run.setAudioPlayback(audio)
        let playerHealth = site.run.health

        XCTAssertTrue(try site.run.enqueuePaintedBlast(center: site.center, radius: radius))
        try site.run.advance(horizontal: 0, jump: false)

        let explosions = audio.recordedCalls().filter {
            if case .explosion = $0 { return true }
            return false
        }
        XCTAssertGreaterThan(explosions.count, 1, "the gunpowder must chain")
        guard case .explosion(let firstCenter, _, _, _) = try XCTUnwrap(explosions.first) else {
            return XCTFail("the first explosion call is an explosion")
        }
        XCTAssertEqual(firstCenter, site.center, "the painted blast leads the tick")
        XCTAssertEqual(site.run.health, playerHealth - 45)
    }
}
