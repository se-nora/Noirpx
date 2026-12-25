@testable import GamePresentation
@testable import SandboxScenarios
@testable import SimulationCore
import XCTest

final class ExplosionPropagationTests: XCTestCase {
    /// Measured: the painted blast queued for tick 10 and its chained blast
    /// both run in the material step of tick 11.
    private let blastTick = 11

    private func cells(x: ClosedRange<Int>, y: ClosedRange<Int>) -> [CellPosition] {
        y.flatMap { cellY in x.map { CellPosition(x: $0, y: cellY) } }
    }

    /// The world inside the border ring. Free blood keeps stepping sideways on
    /// the flat floor, so it counts as empty.
    private func materialView(_ snapshot: SimulationSnapshot) throws -> [Material] {
        try cells(x: 1...78, y: 1...62).map {
            let material = try snapshot.material(at: $0)
            return material == .blood ? .empty : material
        }
    }

    /// A creature in reach of an explosion event dies from it (the weakest
    /// blast deals 100 power, more than any creature survives), so a later
    /// event reaches only creatures earlier ones did not kill: no single
    /// creature can show both events. Crawler A is in reach of the painted
    /// blast only and crawler B of the chained blast only; both dying on the
    /// blast tick is the proof that the creatures applied both events of the
    /// tick. `explosionDamageEvents` is cleared inside `step()`, so the test
    /// cannot read the events themselves afterwards: the two one-reach deaths
    /// on one tick stand in for them.
    func testCrystalWallShadowsAndChainedBlastHitsBothCrawlersInOneTick() throws {
        let scenario = SandboxScenario.explosionPropagation
        var runner = try SandboxRunner(scenario: scenario)
        let paintedCenter = CellPosition(x: 30, y: 26), paintedRadius = 6
        let chainCenter = CellPosition(x: 25, y: 27), chainRadius = 3
        guard case .paintedBlast(let center, let radius)? = scenario.inputs.first?.action else {
            return XCTFail("the scenario starts with a painted blast")
        }
        XCTAssertEqual(center, paintedCenter)
        XCTAssertEqual(radius, paintedRadius)

        let layoutPositions = try XCTUnwrap(scenario.cave).layout.creatures.map(\.position)
        let start = runner.run.creatures
        XCTAssertEqual(start.map(\.position), layoutPositions)
        let crawlerA = try XCTUnwrap(start.first), crawlerB = try XCTUnwrap(start.last)
        func reaches(_ creature: Creature, _ blast: CellPosition, _ radius: Int) -> Bool {
            explosionReachesCreature(dx: creature.center.x - blast.x, dy: creature.center.y - blast.y, radius: radius)
        }
        XCTAssertTrue(reaches(crawlerA, paintedCenter, paintedRadius), "the painted blast reaches crawler A")
        XCTAssertFalse(reaches(crawlerA, chainCenter, chainRadius), "the chained blast does not reach crawler A")
        XCTAssertFalse(reaches(crawlerB, paintedCenter, paintedRadius), "the painted blast does not reach crawler B")
        XCTAssertTrue(reaches(crawlerB, chainCenter, chainRadius), "the chained blast reaches crawler B")

        // Behind the wall and the same squared distance (25) on the open side,
        // outside the chained blast's disk.
        let shadowed = CellPosition(x: 35, y: 26)
        let open = CellPosition(x: 30, y: 21)
        // Reached only by the chained blast: outside the painted disk.
        let chainOnly = [CellPosition(x: 24, y: 27), CellPosition(x: 24, y: 28)]
        let behindWall = cells(x: 35...40, y: 4...29)
        let wall = cells(x: 33...34, y: 20...29)

        var deadTracking: RenderFrameBuilder.DeadCreatureTracking = [:]
        var creationTicks: [Int] = []
        var previousView = try materialView(runner.run.simulation.snapshot)
        var lastChange = 0
        while !runner.isFinished {
            try runner.step()
            let tick = runner.tick
            let snapshot = runner.run.simulation.snapshot
            XCTAssertEqual(runner.run.outcome, .playing, "tick \(tick)")
            XCTAssertEqual(runner.run.health, runner.run.maxHealth, "tick \(tick)")
            // A completed level stops the simulation, so the blast would not apply.
            XCTAssertFalse(runner.run.isLevelComplete, "tick \(tick)")
            for position in behindWall {
                XCTAssertEqual(try snapshot.material(at: position), .solid, "behind the wall \(position), tick \(tick)")
            }
            for position in wall {
                XCTAssertEqual(try snapshot.material(at: position), .crystal, "wall \(position), tick \(tick)")
            }

            let creatures = runner.run.creatures
            if tick < blastTick {
                XCTAssertEqual(creatures.map(\.alive), [true, true], "tick \(tick)")
                XCTAssertEqual(creatures.map(\.position), layoutPositions, "tick \(tick)")
                XCTAssertEqual(try snapshot.material(at: chainCenter), .gunpowder, "seed \(chainCenter), tick \(tick)")
                for position in chainOnly + [open] {
                    XCTAssertEqual(try snapshot.material(at: position), .solid, "\(position), tick \(tick)")
                }
            } else if tick == blastTick {
                XCTAssertEqual(creatures.map(\.alive), [false, false], "both blasts kill their crawler")
                XCTAssertEqual(creatures.map(\.lastDamageSource), [.explosion, .explosion])
                // The flash holds the cells the tick's blasts destroyed (under
                // its cap). Debris thrown by the blast can land in a destroyed
                // cell in the same tick and fill it with rock again, so the
                // open probe is checked against the destroyed cells, not its
                // material.
                let destroyed = snapshot.blastFlash.cells
                XCTAssertLessThan(destroyed.count, BlastFlash.maxCells, "the flash lists every destroyed cell")
                XCTAssertTrue(destroyed.contains(open), "the blast destroys the open side \(open)")
                XCTAssertFalse(destroyed.contains(shadowed), "the blast does not destroy the shadowed \(shadowed)")
                for position in chainOnly {
                    XCTAssertNotEqual(try snapshot.material(at: position), .solid, "chained blast \(position)")
                }
                XCTAssertNotEqual(try snapshot.material(at: chainCenter), .gunpowder, "seed \(chainCenter)")
                XCTAssertEqual(try snapshot.material(at: shadowed), .solid, "shadowed \(shadowed)")
            }

            let flash = snapshot.blastFlash
            // The flash expiry writes an empty flash stamped with the current tick.
            if flash.tick == snapshot.tick, !flash.cells.isEmpty { creationTicks.append(tick) }
            let frame = RenderFrameBuilder.make(
                snapshot: snapshot,
                previousSnapshot: nil,
                character: runner.run.character,
                witch: nil,
                creatures: creatures,
                blastFlash: flash,
                projectileSnapshots: snapshot.projectiles,
                debrisSnapshots: snapshot.debris,
                rigidBodySnapshots: snapshot.rigidBodies,
                deadCreatureTracking: &deadTracking
            )
            if tick == blastTick {
                // Same arithmetic as `RenderFrameBuilder.computeExplosionCameraEvent`;
                // update it when that formula changes.
                let xs = flash.cells.map(\.x), ys = flash.cells.map(\.y)
                let minX = try XCTUnwrap(xs.min()), maxX = try XCTUnwrap(xs.max())
                let minY = try XCTUnwrap(ys.min()), maxY = try XCTUnwrap(ys.max())
                let expectedRadius = max(Float(max(maxX - minX + 1, maxY - minY + 1)) / 2, 1)
                let expectedCenter = SIMD2<Float>(Float(minX + maxX) / 2, Float(minY + maxY) / 2)
                XCTAssertEqual(frame.camera.events, [
                    CameraEvent(kind: .explosion(radius: expectedRadius, center: expectedCenter), tick: snapshot.tick),
                ])
            } else {
                XCTAssertEqual(frame.camera.events, [], "tick \(tick)")
            }

            let view = try materialView(snapshot)
            if view != previousView || !flash.cells.isEmpty || !snapshot.debris.isEmpty { lastChange = tick }
            previousView = view
        }

        XCTAssertEqual(creationTicks, [blastTick], "one flash, on the blast tick")
        XCTAssertTrue((lastChange + 1...lastChange + 10).contains(scenario.durationTicks),
                      "durationTicks \(scenario.durationTicks), last visible change at tick \(lastChange)")
    }
}
