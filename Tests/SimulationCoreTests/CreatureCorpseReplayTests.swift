/// Replay determinism through creature deaths: remains, loot pickups, and a
/// corpse burning to ash, across repeated runs and phased worker counts.
@testable import SimulationCore
import XCTest

final class CreatureCorpseReplayTests: XCTestCase {

    // MARK: - Helpers

    /// One trace row: session digest, run gold, then each pickup's id, position, and age.
    private func traceRow(_ run: CaveRun) -> [UInt64] {
        var row: [UInt64] = [run.sessionDigest, replayWord(run.runGold), replayWord(run.pickups.count)]
        for pickup in run.pickups {
            row.append(pickup.id)
            row.append(replayWord(pickup.position.x))
            row.append(replayWord(pickup.position.y))
            row.append(replayWord(pickup.remainingTicks))
        }
        return row
    }

    /// Damages the creatures at `indices` along their own cells until all are dead.
    private func kill(_ run: inout CaveRun, indices: [Int]) {
        for _ in 0..<10 where indices.contains(where: { run.creatures[$0].alive }) {
            let paths = indices.enumerated().map { offset, index in
                let cell = run.creatures[index].position
                return (projectileId: UInt64(offset + 1),
                        cells: [cell, CellPosition(x: cell.x + 1, y: cell.y)],
                        damageType: DamageType.physical, damageBonus: 0, owner: ProjectileOwner.player)
            }
            run.testInjectDamage(projectilePaths: paths, explosion: nil)
            run.advanceCreatures()
        }
    }

    /// Paints fire on the empty cells of the columns just left and right of a
    /// crawler at `origin`, over its body height.
    private func igniteBeside(_ origin: CellPosition, in run: inout CaveRun) throws {
        let width = species(for: .crawler).width
        for y in origin.y..<(origin.y + species(for: .crawler).height) {
            for x in [origin.x - 1, origin.x + width] {
                let cell = CellPosition(x: x, y: y)
                if run.simulation.materialForGameplay(at: cell) == .empty {
                    try run.testEnqueueMaterial(.fire, at: cell)
                }
            }
        }
    }

    private func containsAsh(_ run: CaveRun, around origin: CellPosition) -> Bool {
        for y in (origin.y - 4)...(origin.y + 30) {
            for x in (origin.x - 8)...(origin.x + 12)
            where run.simulation.materialForGameplay(at: CellPosition(x: x, y: y)) == .ash {
                return true
            }
        }
        return false
    }

    // MARK: - Two identical runs

    func testTwoRunsMatchDigestsAndPickupsOver300Ticks() throws {
        func replay() throws -> (trace: ReplayTrace, kills: Int, maxPickups: Int) {
            var cells: [CellPosition: Material] = [:]
            for x in 0..<96 {
                cells[CellPosition(x: x, y: 0)] = .solid
            }
            // The player stands on a ledge above the exit band (y <= height / 16),
            // so the level does not latch complete and freeze the world.
            for x in 78..<96 {
                cells[CellPosition(x: x, y: 9)] = .solid
            }
            var run = try CaveRun.authored(seed: 2024, width: 96, height: 64, cells: cells,
                                           playerPosition: CellPosition(x: 85, y: 10))
            let origins = [CellPosition(x: 20, y: 1), CellPosition(x: 34, y: 12)]
            var indices: [Int] = []
            for origin in origins {
                let id = try XCTUnwrap(run.requestCreatureSpawn(kind: .crawler, at: origin))
                indices.append(try XCTUnwrap(run.creatures.firstIndex { $0.id == id }))
            }
            kill(&run, indices: indices)
            try igniteBeside(origins[0], in: &run)

            var trace: ReplayTrace = []
            var maxPickups = 0
            for _ in 0..<300 {
                try run.advance(horizontal: 0, jump: false)
                trace.append(traceRow(run))
                maxPickups = max(maxPickups, run.pickups.count)
            }
            XCTAssertFalse(run.levelComplete, "the world kept advancing")
            return (trace, run.runKills, maxPickups)
        }

        let first = try replay()
        let second = try replay()
        XCTAssertEqual(first.kills, 2, "both crawlers die")
        XCTAssertGreaterThanOrEqual(first.maxPickups, 2, "each death drops its guaranteed gold")
        XCTAssertEqual(first.trace.count, 300)
        XCTAssertNil(firstDivergentRow(first.trace, second.trace), "identical runs diverged")
    }

    // MARK: - Phased workers

    func testPhasedWorkersAgreeThroughDeathAndBurn() throws {
        var traces: [ReplayTrace] = []
        for workers in phasedReplayWorkerCounts {
            // The authored floor world, rebuilt on a phased simulation: the
            // player stands on a ledge inside the world and above the exit band
            // (y <= height / 16), so the run keeps playing and the world advances.
            let width = 128
            var floor: [CellPosition: Material] = [:]
            for x in 0..<width {
                floor[CellPosition(x: x, y: 0)] = .solid
            }
            for x in 100..<width {
                floor[CellPosition(x: x, y: 9)] = .solid
            }
            let authored = try CaveRun.authored(seed: 42, width: width, height: 96, cells: floor,
                                                playerPosition: CellPosition(x: 110, y: 10))
            var simulation = Simulation(seed: authored.seed, worldRect: authored.simulation.worldRect,
                                        schedule: try .phased(workers: workers))
            for (position, material) in floor.sorted(by: { ($0.key.y, $0.key.x) < ($1.key.y, $1.key.x) }) {
                try simulation.enqueue(SimulationCommand(tick: 1, position: position, material: material))
            }
            try simulation.advance()
            let spawn = CellPosition(x: 30, y: 1)
            var run = CaveRun(
                seed: authored.seed,
                size: authored.size,
                world: authored.world,
                character: authored.character,
                outcome: .playing,
                simulation: simulation,
                fallLimit: authored.fallLimit,
                creatures: [Creature(id: 1, kind: .crawler, position: spawn)],
                nextCreatureId: 2
            )
            kill(&run, indices: [0])
            try igniteBeside(spawn, in: &run)

            var trace: ReplayTrace = []
            var sawAsh = false
            for _ in 0..<200 {
                try run.advance(horizontal: 0, jump: false)
                trace.append(traceRow(run))
                if !sawAsh {
                    sawAsh = containsAsh(run, around: spawn)
                }
            }
            XCTAssertGreaterThanOrEqual(run.runKills, 1, "workers \(workers): the crawler dies")
            XCTAssertTrue(sawAsh, "workers \(workers): the corpse burns to ash inside the window")
            XCTAssertFalse(run.levelComplete, "workers \(workers): the world kept advancing")
            writeEvidenceLine("corpse-phased workers \(workers) rows \(trace.count) trace \(replayTraceDigest(trace))")
            traces.append(trace)
        }
        for (offset, trace) in traces.enumerated().dropFirst() {
            XCTAssertNil(firstDivergentRow(traces[0], trace),
                         "workers \(phasedReplayWorkerCounts[offset]) diverge from workers \(phasedReplayWorkerCounts[0])")
        }
    }
}
