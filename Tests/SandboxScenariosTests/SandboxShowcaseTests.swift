@testable import SandboxScenarios
import SimulationCore
import XCTest

/// Each catalog scenario's advertised interaction happens inside its time box,
/// and the player stays alive with full health on every tick (a dead player
/// would freeze the world).
final class SandboxShowcaseTests: XCTestCase {
    private func materialCounts(_ snapshot: SimulationSnapshot) -> [Material: Int] {
        var counts: [Material: Int] = [:]
        for chunk in snapshot.fullChunks {
            for material in chunk.cells where material != .empty {
                counts[material, default: 0] += 1
            }
        }
        return counts
    }

    private func cells(x: ClosedRange<Int>, y: ClosedRange<Int>) -> [CellPosition] {
        y.flatMap { cellY in x.map { CellPosition(x: $0, y: cellY) } }
    }

    private func assertPlayerUnharmed(_ runner: SandboxRunner, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(runner.run.outcome, .playing, "tick \(runner.tick)", file: file, line: line)
        XCTAssertEqual(runner.run.health, runner.run.maxHealth, "tick \(runner.tick)", file: file, line: line)
    }

    // MARK: - lava-meets-water

    func testLavaMeetsWaterMakesSteamAndStone() throws {
        var runner = try SandboxRunner(scenario: .lavaMeetsWater)
        let basin = cells(x: 44...83, y: 11...22)
        let snapshot = runner.run.simulation.snapshot
        XCTAssertTrue(try basin.allSatisfy { try snapshot.material(at: $0) == .water }, "basin starts all water")
        let initialWater = materialCounts(snapshot)[.water, default: 0]
        XCTAssertEqual(initialWater, basin.count)

        var sawSteam = false
        var sawWaterLoss = false
        while !runner.isFinished {
            try runner.step()
            let counts = materialCounts(runner.run.simulation.snapshot)
            sawSteam = sawSteam || counts[.steam, default: 0] > 0
            sawWaterLoss = sawWaterLoss || counts[.water, default: 0] < initialWater
            assertPlayerUnharmed(runner)
        }
        XCTAssertTrue(sawSteam, "water boiled into steam")
        XCTAssertTrue(sawWaterLoss, "water was consumed")
        let final = runner.run.simulation.snapshot
        XCTAssertTrue(try basin.contains { try final.material(at: $0) == .solid }, "lava hardened to stone inside the basin")
    }

    // MARK: - firebolt-oil-pool

    func testFireboltsIgniteTheOilPool() throws {
        var runner = try SandboxRunner(scenario: .fireboltOilPool)
        let oilCells = cells(x: 73...114, y: 11...16)
        let nearOil = cells(x: 73...89, y: 11...20)
        let platform = cells(x: 1...18, y: 11...40)
        let initialOil = materialCounts(runner.run.simulation.snapshot)[.oil, default: 0]
        XCTAssertEqual(initialOil, oilCells.count)

        var lastSeen: [UInt64: (tick: Int, cell: CellPosition)] = [:]
        var nearBurningByTick: [Int: Bool] = [:]
        while !runner.isFinished {
            try runner.step()
            let snapshot = runner.run.simulation.snapshot
            for projectile in snapshot.projectiles {
                XCTAssertEqual(projectile.blueprintId, "firebolt")
                lastSeen[projectile.id] = (runner.tick, projectile.cell)
            }
            nearBurningByTick[runner.tick] = try nearOil.contains {
                try snapshot.material(at: $0) == .oil && snapshot.thermalState(at: $0).isBurning
            }
            assertPlayerUnharmed(runner)
        }

        XCTAssertEqual(lastSeen.keys.sorted(), [1, 2], "exactly two firebolts")
        let far = try XCTUnwrap(lastSeen[1])
        let near = try XCTUnwrap(lastSeen[2])
        XCTAssertGreaterThanOrEqual(far.cell.x, 98, "far bolt reaches the far end of the pool")
        XCTAssertGreaterThanOrEqual(near.cell.x, 78, "near bolt reaches the near end of the pool")
        // The near end is not burning before the near bolt lands (the far
        // fire front has not reached it), and it is burning within 4 ticks of
        // the bolt's last observed tick (measured: last seen at 113, impact
        // at 114, oil burning from 117).
        XCTAssertEqual(nearBurningByTick[near.tick - 1], false, "near end already burning before the near bolt landed")
        XCTAssertTrue((near.tick...near.tick + 4).contains { nearBurningByTick[$0] == true },
                      "near bolt ignites the near end")

        let final = runner.run.simulation.snapshot
        XCTAssertTrue(try platform.allSatisfy { try final.material(at: $0) == .solid }, "platform intact")
        let finalOil = materialCounts(final)[.oil, default: 0]
        XCTAssertLessThanOrEqual(finalOil * 2, initialOil, "at least half of the oil burned (\(finalOil) of \(initialOil) left)")
    }

    // MARK: - creatures-lava-trench

    func testCreaturesChaseHaltAtTheTrenchesAndBurn() throws {
        var runner = try SandboxRunner(scenario: .creaturesLavaTrench)
        let scuttlerId = try XCTUnwrap(runner.run.creatures.first { $0.kind == .scuttler }?.id)
        let crawlerId = try XCTUnwrap(runner.run.creatures.first { $0.kind == .crawler }?.id)
        let scuttlerStartX = try XCTUnwrap(runner.run.creature(id: scuttlerId)).position.x
        let crawlerStartX = try XCTUnwrap(runner.run.creature(id: crawlerId)).position.x
        var previousX: [UInt64: Int] = [scuttlerId: scuttlerStartX, crawlerId: crawlerStartX]
        var deathTick: [UInt64: Int] = [:]
        let hazards: Set<Material> = [.fire, .lava, .gold]

        while !runner.isFinished {
            try runner.step()
            let tick = runner.tick
            for id in [scuttlerId, crawlerId] {
                let creature = try XCTUnwrap(runner.run.creature(id: id))
                if creature.alive {
                    XCTAssertNotEqual(creature.state, .idle, "creature \(id) idle at tick \(tick)")
                    XCTAssertNotEqual(creature.state, .wander, "creature \(id) wandering at tick \(tick)")
                    if tick >= 5 { XCTAssertEqual(creature.state, .chase, "creature \(id) at tick \(tick)") }
                } else if deathTick[id] == nil {
                    deathTick[id] = tick
                }
                let x = creature.position.x
                if id == scuttlerId {
                    XCTAssertGreaterThanOrEqual(x, previousX[id]!, "scuttler moved away at tick \(tick)")
                } else {
                    XCTAssertLessThanOrEqual(x, previousX[id]!, "crawler moved away at tick \(tick)")
                }
                previousX[id] = x
            }
            assertPlayerUnharmed(runner)
            let snapshot = runner.run.simulation.snapshot
            for cell in runner.run.character.bodyCells {
                XCTAssertFalse(hazards.contains(try snapshot.material(at: cell)), "\(cell) at tick \(tick)")
            }
        }

        let scuttler = try XCTUnwrap(runner.run.creature(id: scuttlerId))
        let crawler = try XCTUnwrap(runner.run.creature(id: crawlerId))
        for creature in [scuttler, crawler] {
            XCTAssertFalse(creature.alive, "\(creature.kind) died")
            XCTAssertEqual(creature.health, 0)
            XCTAssertEqual(creature.lastDamageSource, .material, "\(creature.kind) died to the trench's fire")
        }
        XCTAssertEqual(scuttler.position.x, 46, "scuttler halts at the left trench edge")
        XCTAssertEqual(crawler.position.x, 78, "crawler halts at the right trench edge")
        XCTAssertGreaterThanOrEqual(scuttler.position.x - scuttlerStartX, 10)
        XCTAssertGreaterThanOrEqual(crawlerStartX - crawler.position.x, 8)
        XCTAssertEqual(runner.run.runKills, 2)
        let lastDeath = try XCTUnwrap(deathTick.values.max())
        XCTAssertLessThanOrEqual(lastDeath, SandboxScenario.creaturesLavaTrench.durationTicks - 30,
                                 "time box leaves about half a second after the last death")
    }
}
