@testable import SandboxScenarios
@testable import SimulationCore
import XCTest

/// The `creature-faction-brawl` showcase: its advertised interactions happen
/// inside the time box, and two runs of it stay digest-identical past the box.
final class CreatureFactionBrawlTests: XCTestCase {
    /// Tick (as `SandboxRunner.tick` after the step) of the last advertised event.
    private static let lastEventTick = 48

    /// The brawl with a longer time box, to compare digests beyond the showcase.
    private func extended(ticks: Int) -> SandboxScenario {
        let base = SandboxScenario.creatureFactionBrawl
        let cave = base.cave!
        return SandboxScenario(
            id: base.id, title: base.title, summary: base.summary,
            durationTicks: ticks, durationRationale: base.durationRationale,
            worldWidth: cave.worldWidth, worldHeight: cave.worldHeight, seed: base.seed,
            layout: cave.layout, inputs: base.inputs, camera: cave.camera)
    }

    func testTimeBoxEndsTenTicksAfterTheLastMeasuredEvent() {
        XCTAssertEqual(SandboxScenario.creatureFactionBrawl.durationTicks, Self.lastEventTick + 10)
    }

    func testBitesHurtBothFactionsAndAlertThePackMateWithoutHurtingThePlayer() throws {
        var runner = try SandboxRunner(scenario: .creatureFactionBrawl)
        let startHealth = runner.run.health
        let startCreatures = Dictionary(uniqueKeysWithValues: runner.run.creatures.map { ($0.id, $0) })
        let crawlerIds = startCreatures.values.filter { $0.kind == .crawler }.map(\.id).sorted()
        XCTAssertEqual(crawlerIds.count, 2)
        let broodKinds: Set<Creature.Kind> = [.broodmite, .broodmaw]
        let broodIds = Set(startCreatures.values.filter { broodKinds.contains($0.kind) }.map(\.id))
        let skitterId = try XCTUnwrap(startCreatures.values.first { $0.kind == .skitter }?.id)

        var lastHealth = startCreatures.mapValues(\.health)
        var cavernVictimTick: Int?
        var broodVictimTick: Int?
        var mateLockTick: Int?
        var mateLockTarget: UInt64?
        var skitterContactTicks = 0
        var latestEvent = 0
        while !runner.isFinished {
            let lockBefore = runner.run.creatures.first { $0.id == crawlerIds[1] }?.lockedTargetId
            try runner.step()
            let tick = runner.tick
            let playerCells = Set(runner.run.character.bodyCells)
            for creature in runner.run.creatures {
                if let before = lastHealth[creature.id], creature.health < before {
                    if creature.kind == .crawler, cavernVictimTick == nil { cavernVictimTick = tick }
                    if broodKinds.contains(creature.kind), broodVictimTick == nil { broodVictimTick = tick }
                }
                lastHealth[creature.id] = creature.health
                if creature.id == crawlerIds[1], lockBefore == nil, let lock = creature.lockedTargetId,
                   mateLockTick == nil {
                    mateLockTick = tick
                    mateLockTarget = lock
                }
                if creature.id == skitterId, creature.bodyCells.contains(where: playerCells.contains) {
                    skitterContactTicks += 1
                    latestEvent = max(latestEvent, 1)
                }
            }
            XCTAssertEqual(runner.run.health, startHealth, "the neutral skitter never bites the player, tick \(tick)")
            XCTAssertEqual(runner.run.outcome, .playing, "tick \(tick)")
        }

        XCTAssertEqual(cavernVictimTick, Self.lastEventTick, "a cavern crawler is bitten by a brood creature")
        XCTAssertEqual(broodVictimTick, Self.lastEventTick, "a brood creature is bitten by a crawler")
        XCTAssertEqual(mateLockTick, Self.lastEventTick, "the pack mate locks on at the end of the first bite tick")
        XCTAssertTrue(mateLockTarget.map(broodIds.contains) ?? false, "the mate locks on a brood attacker")
        XCTAssertGreaterThan(skitterContactTicks, 0, "the skitter touches the idle player")
        latestEvent = max(latestEvent, cavernVictimTick ?? 0, broodVictimTick ?? 0, mateLockTick ?? 0)
        XCTAssertEqual(latestEvent, Self.lastEventTick)
        XCTAssertEqual(SandboxScenario.creatureFactionBrawl.durationTicks, latestEvent + 10)
    }

    func testTwoRunsMatchSessionDigestAtCheckpointsAndAtTheEnd() throws {
        let checkpoints: Set<Int> = [30, 60, 120, 240]
        func digests() throws -> [Int: UInt64] {
            var runner = try SandboxRunner(scenario: extended(ticks: 240))
            var result: [Int: UInt64] = [:]
            while !runner.isFinished {
                try runner.step()
                if checkpoints.contains(runner.tick) { result[runner.tick] = runner.run.sessionDigest }
            }
            return result
        }
        let first = try digests()
        let second = try digests()
        XCTAssertEqual(Set(first.keys), checkpoints)
        XCTAssertEqual(first, second)
    }
}
