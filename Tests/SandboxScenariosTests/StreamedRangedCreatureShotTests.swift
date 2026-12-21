@testable import CaptureComparison
import GamePresentation
@testable import SandboxScenarios
@testable import SimulationCore
import XCTest

final class StreamedRangedCreatureShotTests: XCTestCase {
    private let scenario = SandboxScenario.streamedRangedCreatureShot
    /// The first completed tick with a creature shot in the world, as measured.
    private let firstShotTick = 23
    /// The completed tick on which the shot hits the character, as measured.
    private let hitTick = 41
    private let fullHealth = PlayerVitals.baseMaxHealth * 1000
    private let rangedKinds: Set<Creature.Kind> = [.spitling, .burstback, .turretmoth]

    private func creatureShots(_ run: StreamedRun) -> [ProjectileEntity] {
        run.world.simulation.projectiles.filter {
            if case .creature = $0.owner { return true }
            return false
        }
    }

    /// A generated ranged creature, never placed by the scenario, shoots at
    /// the walking character and the shot hits on the measured tick: health
    /// is full through the tick before, then drops by the species' shot
    /// damage, with the creature shot as the cause.
    func testGeneratedRangedCreatureShotHitsTheCharacterWithinTheTimeBox() throws {
        let streamed = try XCTUnwrap(scenario.streamed)
        XCTAssertEqual(scenario.runKind, .streamed)
        XCTAssertEqual(streamed.start, .gallery(band: 6))
        XCTAssertTrue(scenario.showsPlayerHealth)
        XCTAssertLessThanOrEqual(scenario.durationTicks, hitTick + 30)
        for tick in [1, firstShotTick, hitTick, scenario.durationTicks] {
            XCTAssertTrue(scenario.durationRationale.contains("tick \(tick)"), "tick \(tick)")
        }
        XCTAssertFalse(scenario.inputs.contains {
            if case .cast = $0.action { return true }
            return false
        })

        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        var healthBefore = runner.run.vitals.healthThousandths
        var firstShotSeen = 0
        var hitSeen = false
        while !runner.isFinished {
            try runner.step()
            let tick = runner.tick
            let run = runner.run
            if firstShotSeen == 0, !creatureShots(run).isEmpty { firstShotSeen = tick }
            let health = run.vitals.healthThousandths
            if tick < hitTick {
                XCTAssertEqual(health, fullHealth, "tick \(tick)")
            } else if tick == hitTick {
                hitSeen = true
                XCTAssertLessThan(health, healthBefore)
                XCTAssertEqual(run.vitals.lastDamageCause, .creatureProjectile)
                let hitters = creatureShots(run).filter { entity in
                    entity.lastPath.contains(where: run.world.ownerBodyCells.contains)
                }
                XCTAssertEqual(hitters.count, 1)
                let hitter = try XCTUnwrap(hitters.first)
                guard case .creature(let id, let kind) = hitter.owner else {
                    return XCTFail("the hitting shot is not a creature's")
                }
                XCTAssertTrue(rangedKinds.contains(kind))
                XCTAssertEqual(kind, .spitling)
                XCTAssertEqual(healthBefore - health, species(for: kind).shotHitPoints * 1000)
                let shooter = try XCTUnwrap(run.creatures.first { $0.id == id })
                XCTAssertEqual(shooter.kind, kind)
                XCTAssertNotNil(run.creaturePopulation.identity(of: id), "the shooter is a planned creature")
            } else {
                XCTAssertLessThan(health, fullHealth, "tick \(tick)")
            }
            XCTAssertEqual(run.vitals.outcome, .playing, "tick \(tick)")
            healthBefore = health
        }
        XCTAssertEqual(firstShotSeen, firstShotTick)
        XCTAssertTrue(hitSeen, "the time box reaches the hit tick \(hitTick)")
    }

    /// The id of the creature whose shot is inside the character's body on the
    /// hit tick.
    private func hittingShooterId() throws -> UInt64 {
        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        while runner.tick < hitTick { try runner.step() }
        let run = runner.run
        let hitters = creatureShots(run).filter { $0.lastPath.contains(where: run.world.ownerBodyCells.contains) }
        let hitter = try XCTUnwrap(hitters.first)
        guard case .creature(let id, _) = hitter.owner else {
            XCTFail("the hitting shot is not a creature's")
            return 0
        }
        return id
    }

    /// The character and the shooter (the creature whose shot hits) are inside
    /// the follow camera's view on every tick from the first shot to the hit.
    func testCharacterAndShooterAreInViewFromTheFirstShotToTheHit() throws {
        let streamed = try XCTUnwrap(scenario.streamed)
        let shooterId = try hittingShooterId()
        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        while !runner.isFinished {
            try runner.step()
            let tick = runner.tick
            guard (firstShotTick...hitTick).contains(tick) else { continue }
            let run = runner.run
            let shooter = try XCTUnwrap(run.creatures.first { $0.id == shooterId }, "tick \(tick)")
            let viewport = try XCTUnwrap(ScenarioRender.streamedViewport(
                center: run.character.cameraCenter, longEdgeCells: streamed.cameraLongEdgeCells,
                width: ScenarioCommand.defaultWidth, height: ScenarioCommand.defaultHeight))
            for cell in [shooter.center, run.character.cameraCenter] {
                XCTAssertTrue(viewport.visibleCellRange.x.contains(cell.x), "tick \(tick)")
                XCTAssertTrue(viewport.visibleCellRange.y.contains(cell.y), "tick \(tick)")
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
        XCTAssertEqual(first.run.character, second.run.character)
        XCTAssertEqual(first.run.vitals, second.run.vitals)
        XCTAssertEqual(first.run.creatures, second.run.creatures)
        XCTAssertEqual(first.fingerprint, second.fingerprint)
    }
}
