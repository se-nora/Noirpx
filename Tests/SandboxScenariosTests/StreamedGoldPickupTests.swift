@testable import CaptureComparison
import GamePresentation
@testable import SandboxScenarios
@testable import SimulationCore
import XCTest

final class StreamedGoldPickupTests: XCTestCase {
    private let scenario = SandboxScenario.streamedGoldPickup
    /// The tick the character stops on.
    private let stopTick = 32
    /// The tick the firebolt is cast on.
    private let castTick = 34
    /// The completed ticks on which the scuttler loses a hit point and dies, as measured.
    private let hurtTick = 61
    private let deathTick = 62
    /// The tick the character starts walking to the drop on.
    private let walkTick = 66
    /// The completed tick on which the character collects the drop, as measured.
    private let collectTick = 89

    /// The kill drops gold at a distance from the character, which stays on the
    /// ground until the character walks over and collects it within the time box.
    func testKillDropsGoldTheCharacterWalksOverAndCollects() throws {
        let streamed = try XCTUnwrap(scenario.streamed)
        XCTAssertEqual(scenario.runKind, .streamed)
        XCTAssertEqual(streamed.start, .gallery(band: 3))
        XCTAssertTrue(scenario.showsPlayerHealth)
        for tick in [stopTick, castTick, hurtTick, deathTick, walkTick, collectTick, scenario.durationTicks] {
            XCTAssertTrue(scenario.durationRationale.contains("tick \(tick)"), "tick \(tick)")
        }
        XCTAssertEqual(scenario.inputs.map(\.tick), [1, stopTick, castTick, walkTick])

        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        try runner.step()
        let scuttler = try XCTUnwrap(runner.run.creatures.first { $0.kind == .scuttler })
        let viewport = try XCTUnwrap(ScenarioRender.streamedViewport(
            center: runner.run.character.cameraCenter, longEdgeCells: streamed.cameraLongEdgeCells,
            width: ScenarioCommand.defaultWidth, height: ScenarioCommand.defaultHeight))
        XCTAssertTrue(viewport.visibleCellRange.x.contains(scuttler.center.x))
        XCTAssertTrue(viewport.visibleCellRange.y.contains(scuttler.center.y))

        let lootSeed = LootTable.seed(runSeed: scenario.seed, creatureId: scuttler.id,
                                      deathTick: UInt64(deathTick))
        let drops = LootTable.drops(for: species(for: scuttler.kind), carriedFlask: scuttler.carriedFlask,
                                    seed: lootSeed)
        var goldDrops: [LootDrop] = []
        var gold = 0
        for drop in drops {
            guard case .gold(let amount) = drop, amount > 0 else { continue }
            goldDrops.append(drop)
            gold += amount
        }
        XCTAssertGreaterThan(gold, 0)

        while !runner.isFinished {
            try runner.step()
            let tick = runner.tick
            XCTAssertEqual(runner.run.vitals.outcome, .playing, "tick \(tick)")
            XCTAssertEqual(runner.run.runGold, tick < collectTick ? 0 : gold, "tick \(tick)")
            let dropped = tick >= deathTick && tick < collectTick
            XCTAssertEqual(runner.run.pickups.map(\.drop), dropped ? goldDrops : [], "tick \(tick)")
            if tick == hurtTick {
                let hurt = try XCTUnwrap(runner.run.creatures.first { $0.id == scuttler.id })
                XCTAssertLessThan(hurt.health, scuttler.maxHealth)
                XCTAssertTrue(hurt.alive)
            }
            if tick == deathTick {
                XCTAssertEqual(runner.run.currentTick, UInt64(deathTick), "the loot seed's tick")
                let pickup = try XCTUnwrap(runner.run.pickups.first)
                XCTAssertGreaterThan(runner.run.character.position.x - pickup.position.x, 20,
                                     "the drop is away from the character")
            }
        }
    }

    /// At every captured frame each chunk the follow camera shows is resident,
    /// at the default video size and two smaller ones.
    func testEveryCapturedFollowViewIsResident() throws {
        let streamed = try XCTUnwrap(scenario.streamed)
        let sizes = [(ScenarioCommand.defaultWidth, ScenarioCommand.defaultHeight), (160, 90), (320, 180)]
        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        var frames = 0
        while !runner.isFinished {
            try runner.step()
            guard runner.tick % ScenarioRender.ticksPerFrame == 0 || runner.isFinished else { continue }
            frames += 1
            let resident = runner.run.residentChunks
            for (width, height) in sizes {
                let viewport = try XCTUnwrap(ScenarioRender.streamedViewport(
                    center: runner.run.character.cameraCenter, longEdgeCells: streamed.cameraLongEdgeCells,
                    width: width, height: height))
                let missing = viewport.visibleChunks.positions.filter { !resident.contains($0) }
                XCTAssertEqual(missing, [], "tick \(runner.tick), \(width)x\(height)")
            }
        }
        XCTAssertEqual(frames, (scenario.durationTicks + 1) / 2)
    }

    func testTwoFreshRunnersEndEqual() throws {
        var first = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        var second = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        while !first.isFinished {
            try first.step()
            try second.step()
            XCTAssertEqual(first.run.stateDigest, second.run.stateDigest, "tick \(first.tick)")
        }
        XCTAssertTrue(second.isFinished)
        XCTAssertEqual(first.run.runGold, second.run.runGold)
        XCTAssertEqual(first.run.pickups, second.run.pickups)
        XCTAssertEqual(first.fingerprint, second.fingerprint)
    }
}
