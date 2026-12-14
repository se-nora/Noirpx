@testable import CaptureComparison
import GamePresentation
@testable import SandboxScenarios
@testable import SimulationCore
import XCTest

final class StreamedCreatureEncounterTests: XCTestCase {
    private let scenario = SandboxScenario.streamedCreatureEncounter
    /// The completed tick on which the scuttler bites the character, as measured.
    private let biteTick = 56
    /// The character's health after that bite, as measured.
    private let bittenHealth = 94
    /// The tick the firebolt is cast on.
    private let castTick = 58
    /// The completed ticks on which the scuttler loses a hit point and dies, as measured.
    private let hurtTick = 63
    private let deathTick = 64

    /// The planned scuttler is in the follow camera's view from the first
    /// tick; it bites the character on the measured tick, and the firebolt
    /// cast afterwards hurts and kills it within the time box, which ends when
    /// the run removes the dead scuttler.
    func testCharacterMeetsBitesAndKillsTheScuttler() throws {
        let streamed = try XCTUnwrap(scenario.streamed)
        XCTAssertEqual(scenario.runKind, .streamed)
        XCTAssertEqual(streamed.start, .gallery(band: 3))
        XCTAssertTrue(scenario.showsPlayerHealth)
        for tick in [biteTick, castTick, hurtTick, deathTick, scenario.durationTicks] {
            XCTAssertTrue(scenario.durationRationale.contains("tick \(tick)"), "tick \(tick)")
        }
        XCTAssertEqual(scenario.durationTicks, deathTick + Int(StreamedCreatures.deathRetentionTicks))
        XCTAssertEqual(scenario.inputs.map(\.tick), [1, biteTick, castTick])

        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        try runner.step()
        let scuttler = try XCTUnwrap(runner.run.creatures.first { $0.kind == .scuttler })
        let viewport = try XCTUnwrap(ScenarioRender.streamedViewport(
            center: runner.run.character.cameraCenter, longEdgeCells: streamed.cameraLongEdgeCells,
            width: ScenarioCommand.defaultWidth, height: ScenarioCommand.defaultHeight))
        XCTAssertTrue(viewport.visibleCellRange.x.contains(scuttler.center.x))
        XCTAssertTrue(viewport.visibleCellRange.y.contains(scuttler.center.y))
        guard case .cast(_, let aim) = try XCTUnwrap(scenario.inputs.last).action else {
            return XCTFail("the last input is not a cast")
        }
        XCTAssertEqual(aim, scuttler.center)

        while !runner.isFinished {
            try runner.step()
            let tick = runner.tick
            let health = runner.run.vitals.health
            XCTAssertEqual(health, tick < biteTick ? 100 : bittenHealth, "tick \(tick)")
            XCTAssertEqual(runner.run.vitals.outcome, .playing, "tick \(tick)")
            let listed = runner.run.creatures.first { $0.id == scuttler.id }
            if tick == scenario.durationTicks {
                XCTAssertNil(listed, "the dead scuttler is removed at the end")
                continue
            }
            let current = try XCTUnwrap(listed, "tick \(tick)")
            switch tick {
            case ..<hurtTick:
                XCTAssertEqual(current.health, scuttler.maxHealth, "tick \(tick)")
                XCTAssertTrue(current.alive, "tick \(tick)")
            case hurtTick:
                XCTAssertLessThan(current.health, scuttler.maxHealth)
                XCTAssertTrue(current.alive)
            default:
                XCTAssertFalse(current.alive, "tick \(tick)")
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
